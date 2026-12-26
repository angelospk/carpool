package main

// Blood has no ready WebSocket server, so it gets the same traffic over
// Server-Sent Events. Everything else is the HTTP backend.

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
)

type SSE struct{ *HTTP }

func (s SSE) Watch(ctx context.Context, trip, user int, f func(int64)) error {
	req, err := http.NewRequestWithContext(ctx, "GET", fmt.Sprintf("%s/sse?trip=%d&u=%d", s.base, trip, user), nil)
	if err != nil {
		return err
	}
	res, err := (&http.Client{Transport: s.c.Transport}).Do(req) // no timeout: the stream stays open
	if err != nil {
		return err
	}
	if res.StatusCode != 200 {
		res.Body.Close()
		return fmt.Errorf("sse: %d", res.StatusCode)
	}
	go func() {
		defer res.Body.Close()
		for lines := bufio.NewScanner(res.Body); lines.Scan(); {
			b, ok := strings.CutPrefix(lines.Text(), "data:")
			if !ok {
				continue
			}
			var v struct {
				T int64 `json:"t"`
			}
			if json.Unmarshal([]byte(b), &v) == nil && v.T > 0 {
				f(v.T)
			}
		}
	}()
	return nil
}
