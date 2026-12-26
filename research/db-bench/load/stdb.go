package main

// SpacetimeDB speaks its own HTTP and WebSocket protocol.

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"strings"

	"github.com/coder/websocket"

	"dbbench/data"
)

type Stdb struct {
	h     *HTTP
	token string
}

func newStdb(base string) *Stdb {
	s := &Stdb{h: newHTTP(base)}
	res, err := http.Post(base+"/v1/identity", "application/json", nil)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	defer res.Body.Close()
	var v struct{ Token string }
	_ = json.NewDecoder(res.Body).Decode(&v)
	s.token = v.Token
	return s
}

// call runs a reducer or procedure. refused reports a reducer that returned Err.
func (s *Stdb) call(name string, args ...any) (body []byte, refused bool, err error) {
	b, _ := json.Marshal(args)
	req, _ := http.NewRequest("POST", s.h.base+"/v1/database/dbbench/call/"+name, bytes.NewReader(b))
	req.Header.Set("Authorization", "Bearer "+s.token)
	req.Header.Set("Content-Type", "application/json")
	res, err := s.h.c.Do(req)
	if err != nil {
		return nil, false, err
	}
	defer res.Body.Close()
	body, err = io.ReadAll(res.Body)
	if res.StatusCode != 200 {
		if t := string(body); t == "full" || t == "not allowed" {
			return body, true, nil
		}
		return body, false, fmt.Errorf("%s: %d %.200s", name, res.StatusCode, body)
	}
	return body, false, err
}

func (s *Stdb) ids(name string, args ...any) ([]int, error) {
	b, _, err := s.call(name, args...)
	if err != nil {
		return nil, err
	}
	var out []int
	return out, json.Unmarshal(b, &out)
}

func (s *Stdb) Search(q data.Req) ([]int, error) {
	return s.ids("search", q.User, q.Seats, q.Lug, q.LugN, q.Layer, q.Ally, q.O.Lon, q.O.Lat, q.D.Lon, q.D.Lat, q.From, q.To, data.Haversine(q.O, q.D))
}

type jpt struct {
	X float64 `json:"x"`
	Y float64 `json:"y"`
}

func jpts(line []data.LL) []jpt {
	out := make([]jpt, len(line))
	for i, p := range line {
		out[i] = jpt{p.Lon, p.Lat}
	}
	return out
}

func (s *Stdb) Publish(trip, driver int, line []data.LL, from int64) ([]int, error) {
	return s.ids("publish", trip, driver, jpts(line), data.Km(line), set.Templates[2*driver].Radius, from)
}

func (s *Stdb) Accept(trip, user, seats int) (bool, error) {
	_, refused, err := s.call("accept", trip, user, seats)
	return err == nil && !refused, err
}

func (s *Stdb) Pos(trip, user int, at data.LL, t int64) error {
	_, _, err := s.call("pos", trip, user, at.Lat, at.Lon, t)
	return err
}

var nanos = regexp.MustCompile(`1[6-9]\d{17}`)

func (s *Stdb) Watch(ctx context.Context, trip, _ int, f func(int64)) error {
	c, _, err := websocket.Dial(ctx, "ws"+strings.TrimPrefix(s.h.base, "http")+"/v1/database/dbbench/subscribe", &websocket.DialOptions{
		Subprotocols: []string{"v1.json.spacetimedb"},
		HTTPHeader:   http.Header{"Authorization": {"Bearer " + s.token}},
	})
	if err != nil {
		return err
	}
	c.SetReadLimit(1 << 20)
	msg := fmt.Sprintf(`{"Subscribe":{"query_strings":["SELECT * FROM live_pos WHERE trip = %d"],"request_id":1}}`, trip)
	if err := c.Write(ctx, websocket.MessageText, []byte(msg)); err != nil {
		return err
	}
	go func() {
		defer c.CloseNow()
		for {
			_, b, err := c.Read(ctx)
			if err != nil {
				return
			}
			if os.Getenv("STDB_DEBUG") != "" {
				fmt.Fprintf(os.Stderr, "%.500s\n", b)
			}
			// An update is a delete of the old row and an insert of the new one.
			if i := bytes.Index(b, []byte(`"inserts"`)); i >= 0 {
				if m := nanos.Find(b[i:]); m != nil {
					t, _ := strconv.ParseInt(string(m), 10, 64)
					f(t)
				}
			}
		}
	}()
	return nil
}

// loadStdb fills an empty database with the generated dataset.
func loadStdb(url string) {
	s := newStdb(url)
	send := func(name string, n int, row func(i int) any) {
		for a := 0; a < n; a += 1000 {
			var rows []any
			for i := a; i < min(n, a+1000); i++ {
				rows = append(rows, row(i))
			}
			b, _ := json.Marshal([]any{rows})
			req, _ := http.NewRequest("POST", url+"/v1/database/dbbench/call/"+name, bytes.NewReader(b))
			req.Header.Set("Authorization", "Bearer "+s.token)
			req.Header.Set("Content-Type", "application/json")
			res, err := http.DefaultClient.Do(req)
			if err != nil {
				fmt.Fprintln(os.Stderr, err)
				os.Exit(1)
			}
			body, _ := io.ReadAll(res.Body)
			res.Body.Close()
			if res.StatusCode != 200 {
				fmt.Fprintf(os.Stderr, "%s: %d %.300s\n", name, res.StatusCode, body)
				os.Exit(1)
			}
		}
	}
	type m = map[string]any
	list := func(v []int) []int { return append([]int{}, v...) }
	send("load_people", len(set.Users), func(i int) any {
		u := set.Users[i]
		return m{"id": i, "female": u.Gender == 0, "women_only": u.WomenOnly, "ally": u.Ally, "groups": list(u.Groups), "favs": list(u.Favs), "blocks": list(u.Blocks), "held": []any{}}
	})
	send("load_tmpls", len(set.Templates), func(i int) any {
		t := set.Templates[i]
		return m{"id": i, "driver": t.Driver, "pts": jpts(t.Pts), "km": t.Km, "radius": t.Radius, "layer": t.Layer, "group": t.Group, "lug": t.Lug, "lug_cap": t.LugCap}
	})
	booked := map[int][]int{}
	for _, b := range set.Booked {
		booked[b.Trip] = append(booked[b.Trip], b.User)
	}
	send("load_trips", len(set.Trips), func(i int) any {
		t := set.Trips[i]
		return m{"id": i, "tmpl": t.Tmpl, "earliest": t.Earliest, "latest": t.Latest, "seats": t.SeatsFree, "booked": list(booked[i])}
	})
	send("load_reqs", len(set.Reqs), func(i int) any {
		q := set.Reqs[i]
		return m{"id": i, "user": q.User, "seats": q.Seats, "lug": q.Lug, "layer": q.Layer, "ally": q.Ally, "o": jpt{q.O.Lon, q.O.Lat}, "d": jpt{q.D.Lon, q.D.Lat}, "from": q.From, "to": q.To}
	})
}
