// Command srvgo is the Go bench server. MODE=asis runs the SQL the app runs
// today; MODE=tuned answers reads from memory and keeps PostgreSQL for writes.
package main

import (
	"context"
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/coder/websocket"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

//go:embed gross.sql
var grossSQL string

//go:embed grossfix.sql
var grossFixSQL string

//go:embed waiting.sql
var waitingSQL string

//go:embed accept.sql
var acceptSQL string

var (
	db    *pgxpool.Pool
	mem   *Mem
	tuned = os.Getenv("MODE") == "tuned"
	now   = time.Unix(1798848000, 0).UTC()
	q     = map[string]string{}
	route = os.Getenv("ROUTE_URL")
)

func uid(kind, i int) string { return fmt.Sprintf("%08d-0000-4000-8000-%012d", kind, i) }

var lugs = []string{"none", "cabin", "suitcase", "bulky"}

// hub is internal/ws from the app, unchanged in behaviour.
var hub = struct {
	sync.RWMutex
	subs map[int]map[chan []byte]bool
}{subs: map[int]map[chan []byte]bool{}}

func publish(trip int, b []byte) {
	hub.RLock()
	defer hub.RUnlock()
	for c := range hub.subs[trip] {
		select {
		case c <- b:
		default:
		}
	}
}

type params struct{ r *http.Request }

func (p params) i(k string) int       { n, _ := strconv.Atoi(p.r.URL.Query().Get(k)); return n }
func (p params) f(k string) float64   { n, _ := strconv.ParseFloat(p.r.URL.Query().Get(k), 64); return n }
func (p params) t(k string) time.Time { return time.Unix(int64(p.i(k)), 0).UTC() }

func point(x, y float64) string { return fmt.Sprintf("SRID=4326;POINT(%.6f %.6f)", x, y) }

func fail(w http.ResponseWriter, err error) {
	log.Print(err)
	w.WriteHeader(500)
}

func reply(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(v)
}

func ids(ctx context.Context, sql string, args ...any) ([]int, error) {
	rows, err := db.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []int{}
	for rows.Next() {
		v, err := rows.Values()
		if err != nil {
			return nil, err
		}
		b := v[0].([16]byte)
		n, _ := strconv.Atoi(fmt.Sprintf("%x", b[10:]))
		out = append(out, n)
	}
	return out, rows.Err()
}

// fine stands for the app's second stage: two routing calls per candidate.
func fine(ctx context.Context, n int) error {
	for range n * 2 {
		req, _ := http.NewRequestWithContext(ctx, "GET", route, nil)
		res, err := http.DefaultClient.Do(req)
		if err != nil {
			return err
		}
		_, _ = io.Copy(io.Discard, res.Body)
		res.Body.Close()
	}
	return nil
}

func search(w http.ResponseWriter, r *http.Request) {
	p := params{r}
	var out []int
	var err error
	if tuned {
		out = mem.Search(Query{User: p.i("u"), Seats: p.i("seats"), Lug: p.i("lug"), LugN: p.i("lugn"), Layer: p.i("layer"), Ally: p.i("ally") == 1,
			O: pt{p.f("olon"), p.f("olat")}, D: pt{p.f("dlon"), p.f("dlat")}, From: int64(p.i("from")), To: int64(p.i("to")), Km: p.f("km")})
	} else {
		sql := grossSQL
		if os.Getenv("SQLFIX") == "1" {
			sql = grossFixSQL
		}
		out, err = ids(r.Context(), sql, point(p.f("olon"), p.f("olat")), point(p.f("dlon"), p.f("dlat")), p.t("from"), p.t("to"),
			p.i("seats"), p.f("km"), uid(1, p.i("u")), 20, lugs[p.i("lug")], p.i("lugn"), nil, nil, now, p.i("layer"), p.i("ally") == 1)
	}
	if err == nil && route != "" {
		err = fine(r.Context(), len(out))
	}
	if err != nil {
		fail(w, err)
		return
	}
	reply(w, map[string]any{"ids": out})
}

// publishTrip stores a new route and departure, then looks for waiting requests.
func publishTrip(w http.ResponseWriter, r *http.Request) {
	p, ctx := params{r}, r.Context()
	id, d := p.i("trip"), p.i("driver")
	body, _ := io.ReadAll(r.Body) // "lon lat,lon lat,..."
	line := "SRID=4326;LINESTRING(" + string(body) + ")"
	pts := wkt(line)
	km := p.f("km")
	from := p.t("from")
	err := pgx.BeginFunc(ctx, db, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `INSERT INTO route_templates (id, driver_id, origin, destination, origin_label, destination_label, route_geom, route_km, route_min, seats, osrm_data_version, vehicle_id)
			VALUES ($1,$2,$3,$4,'a','b',$5,$6,$7,3,'bench',$8)`, uid(4, id), uid(1, d), point(pts[0].x, pts[0].y), point(pts[len(pts)-1].x, pts[len(pts)-1].y), line, km, max(1, int(km)), uid(5, d)); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `INSERT INTO trip_occurrences (id, template_id, service_date, depart_earliest, depart_latest, seats_total, seats_free, template_revision, route_geom, route_km, route_min, pricing_mode, vehicle_id, luggage, luggage_capacity)
			VALUES ($1,$2,$3,$4,$5,3,3,1,$6,$7,$8,'formula',$9,'bulky',2)`, uid(3, id), uid(4, id), from.Format("2006-01-02"), from, from.Add(15*time.Minute), line, km, max(1, int(km)), uid(5, d))
		return err
	})
	if err != nil {
		fail(w, err)
		return
	}
	var out []int
	if tuned {
		var radius float64
		if err := db.QueryRow(ctx, `SELECT notify_radius_km::float8 FROM driver_profiles WHERE user_id=$1`, uid(1, d)).Scan(&radius); err != nil {
			fail(w, err)
			return
		}
		t := &tmpl{id: 10_000_000 + id, driver: d, pts: pts, km: km, radius: radius, layer: 2, group: -1, lug: 3, lugCap: 2}
		mem.Add(t, &trip{id: id, t: t, earliest: from.Unix(), latest: from.Unix() + 900, seats: 3})
		out = mem.Waiting(id)
	} else if out, err = ids(ctx, waitingSQL, uid(3, id), now, 20); err != nil {
		fail(w, err)
		return
	}
	reply(w, map[string]any{"ids": out})
}

var errFull = errors.New("full")

func accept(w http.ResponseWriter, r *http.Request) {
	p, ctx := params{r}, r.Context()
	trip, user, seats := p.i("trip"), p.i("u"), max(1, p.i("seats"))
	err := pgx.BeginFunc(ctx, db, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, q["lock_passenger"], uid(1, user)); err != nil {
			return err
		}
		var free int
		var driver string
		if err := tx.QueryRow(ctx, q["lock_trip"], uid(3, trip)).Scan(&free, &driver); err != nil {
			return err
		}
		if free < seats {
			return errFull
		}
		var ok bool
		if err := tx.QueryRow(ctx, q["allowed"], driver, uid(1, user), uid(3, trip)).Scan(&ok); err != nil {
			return err
		}
		if !ok {
			return errFull
		}
		if _, err := tx.Exec(ctx, q["book"], uid(1, user), uid(3, trip), seats); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, q["take"], uid(3, trip), seats); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, q["outbox"], uid(3, trip), uid(1, user))
		return err
	})
	switch {
	case errors.Is(err, errFull):
		w.WriteHeader(409)
	case err != nil:
		fail(w, err)
	default:
		if tuned {
			mem.Took(trip, user, seats)
		}
		reply(w, map[string]any{"ok": true})
	}
}

// member is the app's check for who may send or see a position.
const memberSQL = `SELECT t.driver_id = $2 OR EXISTS (SELECT 1 FROM bookings b WHERE b.occurrence_id = o.id AND b.passenger_id = $2 AND b.status = 'confirmed')
	FROM trip_occurrences o JOIN route_templates t ON t.id = o.template_id WHERE o.id = $1`

func member(ctx context.Context, trip, user int) bool {
	if tuned {
		return mem.Member(trip, user)
	}
	var ok bool
	return db.QueryRow(ctx, memberSQL, uid(3, trip), uid(1, user)).Scan(&ok) == nil && ok
}

func pos(w http.ResponseWriter, r *http.Request) {
	p, ctx := params{r}, r.Context()
	trip, user := p.i("trip"), p.i("u")
	if !member(ctx, trip, user) {
		w.WriteHeader(403)
		return
	}
	if !tuned {
		// Same statements as live.PutFix: check again under a row lock, then upsert.
		err := pgx.BeginFunc(ctx, db, func(tx pgx.Tx) error {
			var a, b bool
			if err := tx.QueryRow(ctx, `SELECT drive_ended_at IS NOT NULL, status = 'cancelled' FROM trip_occurrences WHERE id = $1 FOR SHARE`, uid(3, trip)).Scan(&a, &b); err != nil {
				return err
			}
			var seat bool
			if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM bookings WHERE occurrence_id = $1 AND passenger_id = $2 AND status = 'confirmed')`, uid(3, trip), uid(1, user)).Scan(&seat); err != nil {
				return err
			}
			_, err := tx.Exec(ctx, `INSERT INTO trip_live_positions (occurrence_id, user_id, lat, lon, updated_at) VALUES ($1,$2,$3,$4,clock_timestamp())
				ON CONFLICT (occurrence_id, user_id) DO UPDATE SET lat = EXCLUDED.lat, lon = EXCLUDED.lon, updated_at = EXCLUDED.updated_at`, uid(3, trip), uid(1, user), p.f("lat"), p.f("lon"))
			return err
		})
		if err != nil {
			fail(w, err)
			return
		}
	}
	publish(trip, fmt.Appendf(nil, `{"trip":%d,"lat":%f,"lon":%f,"t":%s}`, trip, p.f("lat"), p.f("lon"), r.URL.Query().Get("t")))
	w.WriteHeader(204)
}

func socket(w http.ResponseWriter, r *http.Request) {
	p := params{r}
	trip := p.i("trip")
	if !member(r.Context(), trip, p.i("u")) {
		w.WriteHeader(403)
		return
	}
	c, err := websocket.Accept(w, r, nil)
	if err != nil {
		return
	}
	defer c.CloseNow()
	ch := make(chan []byte, 16)
	hub.Lock()
	if hub.subs[trip] == nil {
		hub.subs[trip] = map[chan []byte]bool{}
	}
	hub.subs[trip][ch] = true
	hub.Unlock()
	defer func() {
		hub.Lock()
		delete(hub.subs[trip], ch)
		hub.Unlock()
	}()
	ctx := c.CloseRead(r.Context())
	for {
		select {
		case <-ctx.Done():
			return
		case b := <-ch:
			if c.Write(ctx, websocket.MessageText, b) != nil {
				return
			}
		}
	}
}

func main() {
	ctx := context.Background()
	for _, block := range strings.Split(acceptSQL, "-- name: ")[1:] {
		name, sql, _ := strings.Cut(block, "\n")
		q[name] = strings.TrimSuffix(strings.TrimSpace(sql), ";")
	}
	var err error
	if db, err = pgxpool.New(ctx, os.Getenv("DATABASE_URL")); err != nil {
		log.Fatal(err)
	}
	if tuned {
		if mem, err = Load(ctx, db, now); err != nil {
			log.Fatal(err)
		}
	}
	http.DefaultClient.Transport = &http.Transport{MaxIdleConnsPerHost: 64}
	http.HandleFunc("/search", search)
	http.HandleFunc("/publish", publishTrip)
	http.HandleFunc("/accept", accept)
	http.HandleFunc("/pos", pos)
	http.HandleFunc("/ws", socket)
	http.HandleFunc("/health", func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(200) })
	log.Fatal(http.ListenAndServe(":8080", nil))
}
