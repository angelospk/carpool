package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"

	"github.com/coder/websocket"

	"dbbench/data"
)

// Backend is one server under test. ok=false with err=nil means a clean refusal.
type Backend interface {
	Search(q data.Req) ([]int, error)
	Publish(trip, driver int, line []data.LL, from int64) ([]int, error)
	Accept(trip, user, seats int) (bool, error)
	Pos(trip, user int, at data.LL, t int64) error
	// Watch opens a live connection and calls f with the send time of each position.
	Watch(ctx context.Context, trip, user int, f func(sent int64)) error
}

type HTTP struct {
	base string
	c    *http.Client
}

func newHTTP(base string) *HTTP {
	return &HTTP{base, &http.Client{Timeout: 5 * time.Second, Transport: &http.Transport{MaxIdleConnsPerHost: 2000, MaxIdleConns: 4000}}}
}

func (h *HTTP) call(method, path, body string) (int, []byte, error) {
	req, err := http.NewRequest(method, h.base+path, strings.NewReader(body))
	if err != nil {
		return 0, nil, err
	}
	res, err := h.c.Do(req)
	if err != nil {
		return 0, nil, err
	}
	defer res.Body.Close()
	b, err := io.ReadAll(res.Body)
	if res.StatusCode >= 300 && res.StatusCode != 409 {
		return res.StatusCode, b, fmt.Errorf("%s: %d %s", path, res.StatusCode, b)
	}
	return res.StatusCode, b, err
}

func (h *HTTP) ids(method, path, body string) ([]int, error) {
	_, b, err := h.call(method, path, body)
	if err != nil {
		return nil, err
	}
	var v struct {
		IDs []int `json:"ids"`
	}
	return v.IDs, json.Unmarshal(b, &v)
}

func b2i(b bool) int {
	if b {
		return 1
	}
	return 0
}

func (h *HTTP) Search(q data.Req) ([]int, error) {
	return h.ids("GET", fmt.Sprintf("/search?u=%d&olon=%.6f&olat=%.6f&dlon=%.6f&dlat=%.6f&from=%d&to=%d&seats=%d&lug=%d&lugn=%d&layer=%d&ally=%d&km=%.3f",
		q.User, q.O.Lon, q.O.Lat, q.D.Lon, q.D.Lat, q.From, q.To, q.Seats, q.Lug, q.LugN, q.Layer, b2i(q.Ally), data.Haversine(q.O, q.D)), "")
}

func lineText(line []data.LL) string {
	p := make([]string, len(line))
	for i, q := range line {
		p[i] = fmt.Sprintf("%.6f %.6f", q.Lon, q.Lat)
	}
	return strings.Join(p, ",")
}

func (h *HTTP) Publish(trip, driver int, line []data.LL, from int64) ([]int, error) {
	return h.ids("POST", fmt.Sprintf("/publish?trip=%d&driver=%d&from=%d&km=%.1f", trip, driver, from, data.Km(line)), lineText(line))
}

func (h *HTTP) Accept(trip, user, seats int) (bool, error) {
	code, _, err := h.call("POST", fmt.Sprintf("/accept?trip=%d&u=%d&seats=%d", trip, user, seats), "")
	return code == 200, err
}

func (h *HTTP) Pos(trip, user int, at data.LL, t int64) error {
	_, _, err := h.call("POST", fmt.Sprintf("/pos?trip=%d&u=%d&lat=%.6f&lon=%.6f&t=%d", trip, user, at.Lat, at.Lon, t), "")
	return err
}

func (h *HTTP) Watch(ctx context.Context, trip, user int, f func(int64)) error {
	c, _, err := websocket.Dial(ctx, fmt.Sprintf("ws%s/ws?trip=%d&u=%d", strings.TrimPrefix(h.base, "http"), trip, user), nil)
	if err != nil {
		return err
	}
	go func() {
		defer c.CloseNow()
		for {
			_, b, err := c.Read(ctx)
			if err != nil {
				return
			}
			var v struct {
				T int64 `json:"t"`
			}
			if json.Unmarshal(b, &v) == nil && v.T > 0 {
				f(v.T)
			}
		}
	}()
	return nil
}
