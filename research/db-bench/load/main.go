// Command load makes the data, checks answers and drives open-loop load.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"math/rand/v2"
	"os"
	"slices"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"dbbench/data"
)

var (
	users   = flag.Int("n", 1000, "registered users")
	city    = flag.Bool("city", false, "dense city case")
	seed    = flag.Uint64("seed", 42, "")
	url     = flag.String("url", "http://127.0.0.1:55680", "")
	backend = flag.String("backend", "http", "http, sse or stdb")
	rate    = flag.Float64("rate", 10, "requests per second")
	dur     = flag.Duration("dur", 15*time.Second, "")
	warm    = flag.Duration("warm", 3*time.Second, "")
	op      = flag.String("op", "search", "search, pos, mixed, accept, publish")
	samples = flag.Int("samples", 300, "")
	conns   = flag.Int("conns", 1000, "idle websockets")

	set *data.Set
	api Backend
)

func emit(v any) { _ = json.NewEncoder(os.Stdout).Encode(v) }

var nextTrip atomic.Int64

func publishArgs(r *rand.Rand) (int, int, []data.LL, int64) {
	d := r.IntN(set.Drivers)
	a, b := set.Pair(r)
	from := data.Day0 + int64(r.IntN(data.Days))*86400 + int64(6*3600+r.IntN(2)*8*3600+r.IntN(5)*900)
	return int(nextTrip.Add(1)), d, data.Route(r, a, b), from
}

// check compares answers with the reference, then fights for seats.
func check() {
	r := rand.New(rand.NewPCG(*seed, 7))
	ref := NewRef(set)
	searches := func() map[string]int {
		res := map[string]int{"searches": *samples}
		for range *samples {
			q := set.Query(r)
			got, err := api.Search(q)
			if err != nil {
				res["errors"]++
				fmt.Fprintln(os.Stderr, err)
				continue
			}
			must, may := ref.Search(q)
			bad, miss := Judge(got, must, may)
			res["hidden_returned"] += bad
			res["missing"] += miss
			res["answers"] += len(got)
			res["may_total"] += len(may)
		}
		return res
	}
	before := searches()

	pub := map[string]int{}
	for range 60 {
		id, d, line, from := publishArgs(r)
		// A route that waiting people can actually use.
		q := set.Reqs[r.IntN(len(set.Reqs))]
		line, from = data.Route(r, q.O, q.D), q.From
		got, err := api.Publish(id, d, line, from)
		if err != nil {
			pub["errors"]++
			fmt.Fprintln(os.Stderr, err)
			continue
		}
		must, may := ref.Waiting(d, line, from)
		ref.Add(id, d, line, from)
		for _, g := range got {
			if !may[g] {
				pub["hidden_returned"]++
			}
		}
		for _, m := range must {
			if len(got) < 20 && !slices.Contains(got, m) {
				pub["missing"]++
			}
		}
		pub["published"]++
		pub["matches"] += len(got)
	}

	// Seat contention: 16 people go for the same trip at once.
	cont := map[string]int{}
	var mu sync.Mutex
	done := map[int]bool{}
	for cont["trips"] < 60 {
		t := r.IntN(len(set.Trips))
		if done[t] || ref.seats[t] < 1 {
			continue
		}
		done[t] = true
		cont["trips"]++
		free := ref.seats[t]
		var wg sync.WaitGroup
		type won struct{ u int }
		var winners []won
		seen := map[int]bool{}
		for range 16 {
			u := set.Drivers + r.IntN(len(set.Users)-set.Drivers)
			if seen[u] || slices.Contains(ref.booked[t], u) {
				continue
			}
			seen[u] = true
			wg.Add(1)
			go func() {
				defer wg.Done()
				ok, err := api.Accept(t, u, 1)
				mu.Lock()
				defer mu.Unlock()
				if err != nil {
					cont["errors"]++
					fmt.Fprintln(os.Stderr, err)
				}
				if ok {
					winners = append(winners, won{u})
				}
			}()
		}
		wg.Wait()
		cont["accepted"] += len(winners)
		if len(winners) > free {
			cont["oversold"] += len(winners) - free
		}
		tm := set.Templates[set.Trips[t].Tmpl]
		for _, w := range winners {
			// The rule about who may share a car must hold for each winner in turn.
			if !ref.people(tm.Driver, 2, -1, w.u, 2, false, ref.booked[t]) && !blockedOnly(ref, tm.Driver, w.u) {
				cont["rule_broken"]++
			}
			ref.Take(t, w.u, 1)
		}
	}
	after := searches()
	emit(map[string]any{"n": *users, "city": *city, "search": before, "publish": pub, "contention": cont, "search_after": after})
}

// blockedOnly: accept does not look at blocks (the offer was made before), so
// only the women-only rule is judged there.
func blockedOnly(ref *Ref, d, u int) bool {
	a, b := ref.s.Users[d], ref.s.Users[u]
	return slices.Contains(a.Blocks, u) || slices.Contains(b.Blocks, d)
}

type stats struct {
	mu        sync.Mutex
	lat       map[string][]float64
	errs, n   int
	lastError string
}

func (s *stats) add(kind string, ms float64) {
	s.mu.Lock()
	s.lat[kind] = append(s.lat[kind], ms)
	s.mu.Unlock()
}

func pct(v []float64, p float64) float64 {
	if len(v) == 0 {
		return 0
	}
	return float64(int(v[min(len(v)-1, int(p*float64(len(v))))]*100)) / 100
}

// run is open-loop: a request is due at a fixed time whatever the server does,
// and its latency is measured from that time.
func run() {
	r := rand.New(rand.NewPCG(*seed, uint64(time.Now().UnixNano())))
	s := &stats{lat: map[string][]float64{}}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	start := time.Now()
	recordFrom := start.Add(*warm)

	// Live trips: the booked passenger listens, the driver sends.
	type live struct{ trip, driver, rider int }
	var lives []live
	var sent, delivered atomic.Int64
	if *op == "pos" || *op == "mixed" {
		for _, b := range set.Booked {
			d := set.Templates[set.Trips[b.Trip].Tmpl].Driver
			if err := api.Watch(ctx, b.Trip, b.User, func(t int64) {
				if time.Unix(0, t).After(recordFrom) {
					delivered.Add(1)
					s.add("delivery", float64(time.Now().UnixNano()-t)/1e6)
				}
			}); err != nil {
				fmt.Fprintln(os.Stderr, "watch:", err)
				break
			}
			if lives = append(lives, live{b.Trip, d, b.User}); len(lives) == 200 {
				break
			}
		}
	}

	var inflight atomic.Int64
	var wg sync.WaitGroup
	total := int((*warm + *dur).Seconds() * *rate)
	for i := range total {
		due := start.Add(time.Duration(float64(i) / *rate * float64(time.Second)))
		time.Sleep(time.Until(due))
		kind := *op
		if kind == "mixed" {
			// Per active user: search 43%, position 51%, accept 4%, publish 2%.
			switch x := r.IntN(100); {
			case x < 43:
				kind = "search"
			case x < 94:
				kind = "pos"
			case x < 98:
				kind = "accept"
			default:
				kind = "publish"
			}
		}
		rec := due.After(recordFrom)
		var f func() error
		switch kind {
		case "search":
			q := set.Query(r)
			f = func() error { _, err := api.Search(q); return err }
		case "pos":
			l := lives[r.IntN(len(lives))]
			at := set.Templates[set.Trips[l.trip].Tmpl].Pts[r.IntN(60)]
			if rec {
				sent.Add(1)
			}
			f = func() error { return api.Pos(l.trip, l.driver, at, due.UnixNano()) }
		case "accept":
			t, u := r.IntN(len(set.Trips)), set.Drivers+r.IntN(len(set.Users)-set.Drivers)
			f = func() error { _, err := api.Accept(t, u, 1); return err }
		case "publish":
			id, d, line, from := publishArgs(r)
			f = func() error { _, err := api.Publish(id, d, line, from); return err }
		}
		if rec {
			s.n++
		}
		if inflight.Load() >= 3000 {
			if rec {
				s.mu.Lock()
				s.errs++
				s.lastError = "over 3000 in flight"
				s.mu.Unlock()
			}
			continue
		}
		inflight.Add(1)
		wg.Add(1)
		go func() {
			defer wg.Done()
			defer inflight.Add(-1)
			err := f()
			if !rec {
				return
			}
			if err != nil {
				s.mu.Lock()
				s.errs++
				s.lastError = err.Error()
				s.mu.Unlock()
				return
			}
			s.add(kind, float64(time.Since(due).Microseconds())/1000)
		}()
	}
	wg.Wait()
	time.Sleep(500 * time.Millisecond)
	s.mu.Lock()
	defer s.mu.Unlock()
	res := map[string]any{"op": *op, "rate": *rate, "n": *users, "city": *city, "sent": s.n, "errors": s.errs, "secs": dur.Seconds()}
	done := 0
	for k, v := range s.lat {
		slices.Sort(v)
		res[k] = map[string]any{"count": len(v), "p50": pct(v, .5), "p95": pct(v, .95), "p99": pct(v, .99)}
		if k != "delivery" {
			done += len(v)
		}
	}
	res["throughput"] = float64(done) / dur.Seconds()
	if sent.Load() > 0 {
		res["delivered_ratio"] = float64(delivered.Load()) / float64(sent.Load())
	}
	if s.lastError != "" {
		res["last_error"] = s.lastError
	}
	// The targets: search (and writes) p95 < 300 ms, delivery p95 < 1 s, errors < 1%.
	ok := float64(s.errs) <= 0.01*float64(max(1, s.n))
	for k, v := range s.lat {
		limit := 300.0
		if k == "delivery" {
			limit = 1000
		}
		if pct(v, .95) > limit && (k == "search" || k == "delivery" || k == "pos") {
			ok = false
		}
	}
	if d, isSet := res["delivered_ratio"].(float64); isSet && d < 0.99 {
		ok = false
	}
	res["ok"] = ok
	emit(res)
}

// idle opens many websockets and holds them.
func idle() {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	open := 0
	for i := 0; open < *conns; i++ {
		b := set.Booked[i%len(set.Booked)]
		if err := api.Watch(ctx, b.Trip, b.User, func(int64) {}); err != nil {
			fmt.Fprintln(os.Stderr, err)
			break
		}
		open++
	}
	emit(map[string]any{"op": "idle", "open": open})
	time.Sleep(*dur)
}

// acked accepts seats until the server dies and prints every acknowledged one.
func acked() {
	r := rand.New(rand.NewPCG(*seed, 99))
	var mu sync.Mutex
	var wg sync.WaitGroup
	stop := time.Now().Add(*dur)
	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	for range 8 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for time.Now().Before(stop) {
				mu.Lock()
				t, u := r.IntN(len(set.Trips)), set.Drivers+r.IntN(len(set.Users)-set.Drivers)
				mu.Unlock()
				ok, err := api.Accept(t, u, 1)
				if err != nil {
					return
				}
				if ok {
					mu.Lock()
					fmt.Fprintln(out, data.ID(data.KTrip, t)+"|"+data.ID(data.KUser, u))
					mu.Unlock()
				}
			}
		}()
	}
	wg.Wait()
}

// reaccept asks again for every seat that was acknowledged before a crash.
// A booking that survived is refused; one that was lost is accepted again.
func reaccept() {
	seen, lost, errs := 0, 0, 0
	for lines := bufio.NewScanner(os.Stdin); lines.Scan(); {
		a, b, ok := strings.Cut(lines.Text(), "|")
		if !ok {
			continue
		}
		t, _ := strconv.Atoi(a[len(a)-12:])
		u, _ := strconv.Atoi(b[len(b)-12:])
		seen++
		if again, err := api.Accept(t, u, 1); err != nil {
			errs++
		} else if again {
			lost++
		}
	}
	emit(map[string]any{"op": "reaccept", "acked": seen, "lost": lost, "errors": errs})
}

func main() {
	cmd := os.Args[1]
	os.Args = append(os.Args[:1], os.Args[2:]...)
	flag.Parse()
	set = data.Generate(*users, *city, *seed)
	nextTrip.Store(1_000_000 + time.Now().Unix()%1_000_000*1000)
	switch *backend {
	case "stdb":
		api = newStdb(*url)
	case "sse":
		api = SSE{newHTTP(*url)}
	default:
		api = newHTTP(*url)
	}
	switch cmd {
	case "gen":
		set.SQL(os.Stdout)
	case "check":
		check()
	case "run":
		run()
	case "idle":
		idle()
	case "acked":
		acked()
	case "reaccept":
		reaccept()
	case "loadstdb":
		loadStdb(*url)
	}
}
