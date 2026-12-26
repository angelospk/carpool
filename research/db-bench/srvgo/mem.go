package main

// The "tuned" mode: active trips in memory, PostgreSQL stays the source of truth.

import (
	"context"
	"math"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

type pt struct{ x, y float64 }

const (
	mLat = 111132.0
	cell = 0.02 // degrees, about 2 km
	day  = 86400
)

// metres per degree of longitude at latitude y
func mLon(y float64) float64 { return 111320.0 * math.Cos(y*math.Pi/180) }

type tmpl struct {
	id, driver         int
	pts                []pt
	km, radius         float64
	layer, group       int
	lug, lugCap        int
	trips              []*trip
}

type trip struct {
	id               int
	t                *tmpl
	earliest, latest int64
	seats, lugUsed   int
	booked           []int
}

type user struct {
	female, womenOnly, ally bool
	groups, favs, blocks    []int
	held                    [][2]int64 // departure..arrival of the seats this person holds
}

type wreq struct {
	id, user, seats, lug, layer int
	ally                        bool
	o, d                        pt
	from, to                    int64
}

type Mem struct {
	mu    sync.RWMutex
	users []user
	tmpls map[int]*tmpl
	trips map[int]*trip
	grid  map[uint64][]*tmpl
	reqs  []wreq // oldest first
	now   int64
}

func key(ix, iy int) uint64 { return uint64(uint32(ix))<<32 | uint64(uint32(iy)) }

// index puts a route in every grid cell within its radius of the line.
func (m *Mem) index(t *tmpl) {
	seen := map[uint64]bool{}
	for i := 1; i < len(t.pts); i++ {
		a, b := t.pts[i-1], t.pts[i]
		dy, dx := t.radius*1000/mLat, t.radius*1000/mLon(a.y)
		for ix := int(math.Floor((min(a.x, b.x) - dx) / cell)); ix <= int(math.Floor((max(a.x, b.x)+dx)/cell)); ix++ {
			for iy := int(math.Floor((min(a.y, b.y) - dy) / cell)); iy <= int(math.Floor((max(a.y, b.y)+dy)/cell)); iy++ {
				k := key(ix, iy)
				if !seen[k] {
					seen[k] = true
					m.grid[k] = append(m.grid[k], t)
				}
			}
		}
	}
}

// locate returns the distance in metres from p to the line, and how far along
// the line (0..1, in metres) the closest point is. The app's search query
// binds its points as geography, so PostGIS also measures this in metres.
func locate(pts []pt, p pt) (float64, float64) {
	kx := mLon(p.y)
	best, at, along := math.MaxFloat64, 0.0, 0.0
	for i := 1; i < len(pts); i++ {
		a, b := pts[i-1], pts[i]
		mx, my := (b.x-a.x)*kx, (b.y-a.y)*mLat
		px, py := (p.x-a.x)*kx, (p.y-a.y)*mLat
		l2 := mx*mx + my*my
		u := 0.0
		if l2 > 0 {
			u = max(0, min(1, (px*mx+py*my)/l2))
		}
		l := math.Sqrt(l2)
		if d := (px-u*mx)*(px-u*mx) + (py-u*my)*(py-u*my); d < best {
			best, at = d, along+u*l
		}
		along += l
	}
	if along > 0 {
		at /= along
	}
	return math.Sqrt(best), at
}

func shares(a, b []int) bool {
	for _, x := range a {
		if slices.Contains(b, x) {
			return true
		}
	}
	return false
}

// visible applies every rule about people: layers, blocks, ally, women only.
func (m *Mem) visible(t *tmpl, booked []int, p, layer int, ally bool) bool {
	if p == t.driver {
		return false
	}
	d, u := &m.users[t.driver], &m.users[p]
	if t.layer != 2 && !slices.Contains(d.favs, p) && !(t.layer == 1 && slices.Contains(u.groups, t.group)) {
		return false
	}
	if layer != 2 && !slices.Contains(u.favs, t.driver) && !(layer == 1 && shares(u.groups, d.groups)) {
		return false
	}
	if ally && !d.ally {
		return false
	}
	if slices.Contains(d.blocks, p) || slices.Contains(u.blocks, t.driver) || slices.Contains(booked, p) {
		return false
	}
	// women only, for the whole car
	var buf [12]int
	car := append(append(buf[:0], t.driver, p), booked...)
	for _, a := range car {
		if !m.users[a].womenOnly {
			continue
		}
		for _, b := range car {
			if b != a && !m.users[b].female {
				return false
			}
		}
	}
	return true
}

type Query struct {
	User, Seats, Lug, LugN, Layer int
	Ally                          bool
	O, D                          pt
	From, To                      int64
	Km                            float64
}

type hit struct {
	id     int
	shared float64
}

func (m *Mem) Search(q Query) []int {
	m.mu.RLock()
	defer m.mu.RUnlock()
	var hits []hit
	for _, t := range m.grid[key(int(math.Floor(q.O.x/cell)), int(math.Floor(q.O.y/cell)))] {
		shared := -1.0 // geometry is computed once per route, and only if a trip needs it
		done := false
		for _, o := range t.trips {
			if o.earliest > q.To || o.latest < q.From || o.earliest <= m.now || o.seats < q.Seats ||
				t.lug < q.Lug || t.lugCap-o.lugUsed < q.LugN {
				continue
			}
			if !m.visible(t, o.booked, q.User, q.Layer, q.Ally) || m.holds(q.User, o) {
				continue
			}
			if !done {
				done = true
				do, fo := locate(t.pts, q.O)
				if do <= t.radius*1000 {
					if dd, fd := locate(t.pts, q.D); dd <= t.radius*1000 && fo < fd {
						shared = (fd - fo) * t.km
					}
				}
			}
			if shared < max(1, 0.2*q.Km) {
				break
			}
			hits = append(hits, hit{o.id, shared})
		}
	}
	slices.SortFunc(hits, func(a, b hit) int {
		if a.shared != b.shared {
			if a.shared > b.shared {
				return -1
			}
			return 1
		}
		return a.id - b.id
	})
	out := make([]int, 0, 20)
	for _, h := range hits[:min(20, len(hits))] {
		out = append(out, h.id)
	}
	return out
}

func (o *trip) span() [2]int64 {
	return [2]int64{o.earliest, o.latest + int64(max(1, int(o.t.km)))*60}
}

// holds is the app's PassengerHolds: one seat per person at any one time.
func (m *Mem) holds(p int, o *trip) bool {
	a := o.span()
	for _, b := range m.users[p].held {
		if b[0] < a[1] && a[0] < b[1] {
			return true
		}
	}
	return false
}

// Waiting returns the open requests a new trip could answer, longest wait first.
func (m *Mem) Waiting(tripID int) []int {
	m.mu.RLock()
	defer m.mu.RUnlock()
	o := m.trips[tripID]
	out := []int{}
	if o == nil {
		return out
	}
	t := o.t
	for i := range m.reqs {
		r := &m.reqs[i]
		if r.to <= m.now || r.from > o.latest || r.to < o.earliest || r.seats > o.seats || t.lug < r.lug {
			continue
		}
		if !m.visible(t, o.booked, r.user, r.layer, r.ally) {
			continue
		}
		do, fo := locate(t.pts, r.o)
		if do > t.radius*1000 {
			continue
		}
		if dd, fd := locate(t.pts, r.d); dd > t.radius*1000 || fo >= fd {
			continue
		}
		if out = append(out, r.id); len(out) == 20 {
			break
		}
	}
	return out
}

func (m *Mem) Add(t *tmpl, o *trip) {
	m.mu.Lock()
	defer m.mu.Unlock()
	t.trips = append(t.trips, o)
	m.tmpls[t.id] = t
	m.trips[o.id] = o
	m.index(t)
}

func (m *Mem) Took(tripID, p, seats int) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if o := m.trips[tripID]; o != nil {
		o.seats -= seats
		o.booked = append(o.booked, p)
		m.users[p].held = append(m.users[p].held, o.span())
	}
}

// Member says whether p may see this trip's live position.
func (m *Mem) Member(tripID, p int) bool {
	m.mu.RLock()
	defer m.mu.RUnlock()
	o := m.trips[tripID]
	return o != nil && (o.t.driver == p || slices.Contains(o.booked, p))
}

// idx reads the number back out of a bench uuid.
func idx(s string) int {
	n, _ := strconv.Atoi(s[len(s)-12:])
	return n
}

func wkt(s string) []pt {
	s = s[strings.IndexByte(s, '(')+1 : len(s)-1]
	var out []pt
	for _, p := range strings.Split(s, ",") {
		x, y, _ := strings.Cut(p, " ")
		a, _ := strconv.ParseFloat(x, 64)
		b, _ := strconv.ParseFloat(y, 64)
		out = append(out, pt{a, b})
	}
	return out
}

func Load(ctx context.Context, db *pgxpool.Pool, now time.Time) (*Mem, error) {
	m := &Mem{tmpls: map[int]*tmpl{}, trips: map[int]*trip{}, grid: map[uint64][]*tmpl{}, now: now.Unix()}
	each := func(sql string, f func(scan func(...any) error) error) error {
		rows, err := db.Query(ctx, sql)
		if err != nil {
			return err
		}
		defer rows.Close()
		for rows.Next() {
			if err := f(rows.Scan); err != nil {
				return err
			}
		}
		return rows.Err()
	}
	var id, a, b string
	err := each(`SELECT id::text, gender, women_only, ally FROM users ORDER BY id`, func(scan func(...any) error) error {
		var u user
		if err := scan(&id, &a, &u.womenOnly, &u.ally); err != nil {
			return err
		}
		u.female = a == "female"
		m.users = append(m.users, u)
		return nil
	})
	if err != nil {
		return nil, err
	}
	pairs := func(sql string, f func(x, y int)) error {
		return each(sql, func(scan func(...any) error) error {
			if err := scan(&a, &b); err != nil {
				return err
			}
			f(idx(a), idx(b))
			return nil
		})
	}
	if err := pairs(`SELECT user_id::text, group_id::text FROM group_members WHERE left_at IS NULL`, func(u, g int) { m.users[u].groups = append(m.users[u].groups, g) }); err != nil {
		return nil, err
	}
	if err := pairs(`SELECT owner_id::text, other_id::text FROM bench_favourites`, func(u, v int) { m.users[u].favs = append(m.users[u].favs, v) }); err != nil {
		return nil, err
	}
	if err := pairs(`SELECT blocker_id::text, blocked_id::text FROM blocks`, func(u, v int) { m.users[u].blocks = append(m.users[u].blocks, v) }); err != nil {
		return nil, err
	}
	err = each(`SELECT t.id::text, t.driver_id::text, coalesce(t.group_id::text,''), t.layer, t.route_km::float8, d.notify_radius_km::float8, ST_AsText(t.route_geom)
		FROM route_templates t JOIN driver_profiles d ON d.user_id = t.driver_id WHERE t.active`, func(scan func(...any) error) error {
		t := &tmpl{group: -1}
		var line, g string
		if err := scan(&id, &a, &g, &t.layer, &t.km, &t.radius, &line); err != nil {
			return err
		}
		t.id, t.driver, t.pts = idx(id), idx(a), wkt(line)
		if g != "" {
			t.group = idx(g)
		}
		m.tmpls[t.id] = t
		m.index(t)
		return nil
	})
	if err != nil {
		return nil, err
	}
	err = each(`SELECT id::text, template_id::text, extract(epoch FROM depart_earliest)::bigint, extract(epoch FROM depart_latest)::bigint,
		seats_free, array_position(enum_range(NULL::luggage_size), luggage)-1, luggage_capacity
		FROM trip_occurrences WHERE status='scheduled' ORDER BY id`, func(scan func(...any) error) error {
		o := &trip{}
		var lug, cp int
		if err := scan(&id, &a, &o.earliest, &o.latest, &o.seats, &lug, &cp); err != nil {
			return err
		}
		o.id, o.t = idx(id), m.tmpls[idx(a)]
		o.t.lug, o.t.lugCap = lug, cp
		o.t.trips = append(o.t.trips, o)
		m.trips[o.id] = o
		return nil
	})
	if err != nil {
		return nil, err
	}
	if err := pairs(`SELECT occurrence_id::text, passenger_id::text FROM bookings WHERE status='confirmed'`, func(t, u int) {
		m.trips[t].booked = append(m.trips[t].booked, u)
		m.users[u].held = append(m.users[u].held, m.trips[t].span())
	}); err != nil {
		return nil, err
	}
	err = each(`SELECT id::text, passenger_id::text, seats, array_position(enum_range(NULL::luggage_size), luggage)-1, layer, ally,
		ST_X(origin), ST_Y(origin), ST_X(destination), ST_Y(destination),
		extract(epoch FROM window_start)::bigint, extract(epoch FROM window_end)::bigint
		FROM ride_requests WHERE status='open' ORDER BY created_at, id`, func(scan func(...any) error) error {
		var r wreq
		if err := scan(&id, &a, &r.seats, &r.lug, &r.layer, &r.ally, &r.o.x, &r.o.y, &r.d.x, &r.d.y, &r.from, &r.to); err != nil {
			return err
		}
		r.id, r.user = idx(id), idx(a)
		m.reqs = append(m.reqs, r)
		return nil
	})
	return m, err
}
