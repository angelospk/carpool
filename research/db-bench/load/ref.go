package main

// The brute-force reference. It shares no matching code with any server: every
// trip is checked against every rule, with no index.

import (
	"math"
	"slices"

	"dbbench/data"
)

type Ref struct {
	ext     map[int]bool
	s       *data.Set
	booked  map[int][]int // trip → passengers
	seats   []int
	ids     []int // ids of published trips, after the generated ones
	base    int
}

func NewRef(s *data.Set) *Ref {
	cp := *s
	cp.Templates = slices.Clone(s.Templates)
	cp.Trips = slices.Clone(s.Trips)
	s = &cp
	r := &Ref{ext: map[int]bool{}, s: s, booked: map[int][]int{}, seats: make([]int, len(s.Trips))}
	r.base = len(s.Trips)
	for i, t := range s.Trips {
		r.seats[i] = t.SeatsFree
	}
	for _, b := range s.Booked {
		r.booked[b.Trip] = append(r.booked[b.Trip], b.User)
	}
	return r
}

// Add puts a published trip into the reference under the id the server knows.
func (r *Ref) Add(id, driver int, line []data.LL, from int64) {
	t := r.s.Templates[2*driver]
	t.Pts, t.Km, t.Layer, t.Group, t.Seats, t.Lug, t.LugCap = line, data.Km(line), 2, -1, 3, 3, 2
	r.s.Templates = append(r.s.Templates, t)
	r.s.Trips = append(r.s.Trips, data.Trip{Tmpl: len(r.s.Templates) - 1, Earliest: from, Latest: from + 900, SeatsFree: 3})
	r.seats = append(r.seats, 3)
	r.ids = append(r.ids, id)
}

func (r *Ref) Take(trip, user, seats int) {
	r.seats[trip] -= seats
	r.booked[trip] = append(r.booked[trip], user)
}

// place gives the distance in km from p to the line and the position along it.
func place(line []data.LL, p data.LL) (dist, frac float64) {
	k := math.Cos(p.Lat * math.Pi / 180)
	dist = math.Inf(1)
	total, at := 0.0, 0.0
	for i := 0; i+1 < len(line); i++ {
		a, b := line[i], line[i+1]
		mx, my := (b.Lon-a.Lon)*k*111.32, (b.Lat-a.Lat)*111.13
		qx, qy := (p.Lon-a.Lon)*k*111.32, (p.Lat-a.Lat)*111.13
		seg := math.Hypot(mx, my)
		u := 0.0
		if seg > 0 {
			u = math.Min(1, math.Max(0, (qx*mx+qy*my)/(seg*seg)))
		}
		if d := math.Hypot(qx-u*mx, qy-u*my); d < dist {
			dist, at = d, total+u*seg
		}
		total += seg
	}
	return dist, at / total
}

// people is every rule that is about who, not where. No tolerance here.
func (r *Ref) people(driver, layer, group, p, qLayer int, ally bool, booked []int) bool {
	u := r.s.Users
	share := false
	for _, g := range u[p].Groups {
		share = share || slices.Contains(u[driver].Groups, g)
	}
	driverShows := layer == 2 || slices.Contains(u[driver].Favs, p) || layer == 1 && slices.Contains(u[p].Groups, group)
	passengerWants := qLayer == 2 || slices.Contains(u[p].Favs, driver) || qLayer == 1 && share
	if p == driver || !driverShows || !passengerWants || ally && !u[driver].Ally ||
		slices.Contains(u[driver].Blocks, p) || slices.Contains(u[p].Blocks, driver) || slices.Contains(booked, p) {
		return false
	}
	car := append([]int{driver, p}, booked...)
	for _, a := range car {
		for _, b := range car {
			if u[a].WomenOnly && a != b && u[b].Gender != 0 {
				return false
			}
		}
	}
	return true
}

// holds: the passenger already has a seat on a trip that overlaps this one.
func (r *Ref) holds(p int, o data.Trip) bool {
	end := func(t data.Trip) int64 { return t.Latest + int64(max(1, int(r.s.Templates[t.Tmpl].Km)))*60 }
	for i, riders := range r.booked {
		h := r.s.Trips[i]
		if h.Earliest < end(o) && o.Earliest < end(h) && slices.Contains(riders, p) {
			return true
		}
	}
	return false
}

type cand struct {
	id     int
	shared float64
}

// Search returns every trip that must match and every trip that may match
// (the difference is the 1% band where two map formulas can disagree).
func (r *Ref) Search(q data.Req) (must []cand, may map[int]float64) {
	may = map[int]float64{}
	km := math.Round(data.Haversine(q.O, q.D)*1000) / 1000
	floor := math.Max(1, 0.2*km)
	for i, tr := range r.s.Trips {
		t := &r.s.Templates[tr.Tmpl]
		if tr.Earliest > q.To || tr.Latest < q.From || tr.Earliest <= data.Now || r.seats[i] < q.Seats || t.Lug < q.Lug {
			continue
		}
		if t.LugCap < q.LugN || !r.people(t.Driver, t.Layer, t.Group, q.User, q.Layer, q.Ally, r.booked[i]) || r.holds(q.User, tr) {
			continue
		}
		do, fo := place(t.Pts, q.O)
		if do > t.Radius*1.01 {
			continue
		}
		dd, fd := place(t.Pts, q.D)
		shared := (fd - fo) * t.Km
		if dd > t.Radius*1.01 || fo >= fd+0.002 || shared < floor-0.1 {
			continue
		}
		id := i
		if i >= r.base {
			id = r.ids[i-r.base]
		}
		may[id] = shared
		if do <= t.Radius*0.99 && dd <= t.Radius*0.99 && fo+0.002 < fd && shared >= floor+0.1 {
			must = append(must, cand{id, shared})
		}
	}
	return must, may
}

// Judge returns (hidden trips returned, missing trips).
func Judge(got []int, must []cand, may map[int]float64) (bad, missing int) {
	low := math.Inf(1)
	for _, id := range got {
		s, ok := may[id]
		if !ok {
			bad++
			continue
		}
		low = math.Min(low, s)
	}
	for _, c := range must {
		if slices.Contains(got, c.id) {
			continue
		}
		if len(got) < 20 || c.shared > low+0.3 {
			missing++
		}
	}
	return bad, missing
}

// Waiting is the reverse: which open requests a newly published trip answers.
func (r *Ref) Waiting(driver int, line []data.LL, from int64) (must []int, may map[int]bool) {
	may = map[int]bool{}
	t := r.s.Templates[2*driver]
	for i, q := range r.s.Reqs {
		if q.To <= data.Now || q.From > from+900 || q.To < from || q.Seats > 3 ||
			!r.people(driver, 2, -1, q.User, q.Layer, q.Ally, nil) {
			continue
		}
		do, fo := place(line, q.O)
		dd, fd := place(line, q.D)
		if do > t.Radius*1.01 || dd > t.Radius*1.01 || fo >= fd+0.002 {
			continue
		}
		may[i] = true
		if do <= t.Radius*0.99 && dd <= t.Radius*0.99 && fo+0.002 < fd {
			must = append(must, i)
		}
	}
	return must, may
}
