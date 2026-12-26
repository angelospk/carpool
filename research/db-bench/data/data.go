// Package data makes the synthetic dataset. Same (users, city, seed) → same data.
package data

import (
	"fmt"
	"math"
	"math/rand/v2"
)

type LL struct{ Lon, Lat float64 }

type User struct {
	Gender    int // 0 female, 1 male, 2 non_binary
	WomenOnly bool
	Ally      bool
	Groups    []int
	Favs      []int
	Blocks    []int
}

type Template struct {
	Driver  int
	Pts     []LL
	Km      float64
	Min     int
	Layer   int // 0 favourites, 1 group, 2 everyone
	Group   int // -1 none
	Radius  float64
	Seats   int
	Lug     int // 0 none,1 cabin,2 suitcase,3 bulky
	LugCap  int
}

type Trip struct {
	Tmpl             int
	Earliest, Latest int64
	SeatsFree        int
}

type Booking struct{ Trip, User int }

type Req struct {
	User               int
	O, D               LL
	From, To           int64
	Seats, Lug, LugN   int
	Layer              int
	Ally               bool
}

type Set struct {
	Users     []User
	Drivers   int
	Groups    int
	Templates []Template
	Trips     []Trip
	Booked    []Booking
	Reqs      []Req
	City      bool
}

const (
	Day0 = int64(1798934400) // 2027-01-04 00:00 UTC (Monday)
	Now  = Day0 - 86400
	Days = 5
)

// Evros and Thrace towns; weights roughly follow population.
var towns = []struct {
	p LL
	w int
}{
	{LL{25.874, 40.845}, 30}, // Alexandroupoli
	{LL{26.529, 41.503}, 14}, // Orestiada
	{LL{26.494, 41.348}, 10}, // Didymoteicho
	{LL{26.299, 41.193}, 5},  // Soufli
	{LL{26.170, 40.895}, 4},  // Feres
	{LL{25.690, 40.947}, 3},  // Sapes
	{LL{25.404, 41.122}, 20}, // Komotini
	{LL{24.886, 41.134}, 14}, // Xanthi
}

func pickTown(r *rand.Rand) int {
	n := 0
	for _, t := range towns {
		n += t.w
	}
	k := r.IntN(n)
	for i, t := range towns {
		if k < t.w {
			return i
		}
		k -= t.w
	}
	return 0
}

func Haversine(a, b LL) float64 {
	const R = 6371.0088
	la1, la2 := a.Lat*math.Pi/180, b.Lat*math.Pi/180
	dLa, dLo := la2-la1, (b.Lon-a.Lon)*math.Pi/180
	h := math.Sin(dLa/2)*math.Sin(dLa/2) + math.Cos(la1)*math.Cos(la2)*math.Sin(dLo/2)*math.Sin(dLo/2)
	return 2 * R * math.Asin(math.Sqrt(h))
}

func jitter(r *rand.Rand, p LL, km float64) LL {
	return LL{round6(p.Lon + (r.Float64()*2-1)*km/84), round6(p.Lat + (r.Float64()*2-1)*km/111)}
}
func round6(x float64) float64 { return math.Round(x*1e6) / 1e6 }

// Pair returns an origin and a destination the way both trips and searches are drawn.
func (s *Set) Pair(r *rand.Rand) (LL, LL) {
	if s.City {
		// Thessaloniki box, about 14 x 10 km.
		pt := func() LL { return LL{round6(22.88 + r.Float64()*0.16), round6(40.57 + r.Float64()*0.09)} }
		a := pt()
		for {
			b := pt()
			if Haversine(a, b) > 3 {
				return a, b
			}
		}
	}
	i := pickTown(r)
	for {
		if j := pickTown(r); j != i {
			return jitter(r, towns[i].p, 1.5), jitter(r, towns[j].p, 1.5)
		}
	}
}

// Route is a wavy line between two points; real roads are not straight.
func Route(r *rand.Rand, a, b LL) []LL {
	const n = 60
	amp := (r.Float64()*2 - 1) * 0.004
	dx, dy := b.Lon-a.Lon, b.Lat-a.Lat
	l := math.Hypot(dx, dy)
	pts := make([]LL, n)
	for i := range pts {
		f := float64(i) / (n - 1)
		w := amp * math.Sin(f*math.Pi*3)
		pts[i] = LL{round6(a.Lon + dx*f - dy/l*w), round6(a.Lat + dy*f + dx/l*w)}
	}
	return pts
}

func Km(pts []LL) float64 {
	s := 0.0
	for i := 1; i < len(pts); i++ {
		s += Haversine(pts[i-1], pts[i])
	}
	return math.Round(s*10) / 10
}

func Generate(users int, city bool, seed uint64) *Set {
	r := rand.New(rand.NewPCG(seed, seed^0x9e3779b97f4a7c15))
	s := &Set{City: city, Users: make([]User, users), Drivers: max(10, users*15/100)}
	s.Groups = max(5, users/100)
	for i := range s.Users {
		u := &s.Users[i]
		switch x := r.IntN(100); {
		case x < 45:
			u.Gender = 0
			u.WomenOnly = r.IntN(5) == 0
		case x < 98:
			u.Gender = 1
		default:
			u.Gender = 2
		}
		u.Ally = r.IntN(10) < 3
		if x := r.IntN(10); x >= 4 {
			u.Groups = []int{r.IntN(s.Groups)}
			if x == 9 {
				if g := r.IntN(s.Groups); g != u.Groups[0] {
					u.Groups = append(u.Groups, g)
				}
			}
		}
		seen := map[int]bool{i: true}
		for range r.IntN(6) {
			if v := r.IntN(users); !seen[v] {
				seen[v] = true
				u.Favs = append(u.Favs, v)
			}
		}
		if r.IntN(200) == 0 {
			if v := r.IntN(users); v != i {
				u.Blocks = []int{v}
			}
		}
	}
	for d := range s.Drivers {
		a, b := s.Pair(r)
		radius := 2.0 + float64(r.IntN(2))
		layer, group := 2, -1
		switch x := r.IntN(10); {
		case x == 0:
			layer = 0
		case x <= 2 && len(s.Users[d].Groups) > 0:
			layer, group = 1, s.Users[d].Groups[0]
		}
		seats, lug := 1+r.IntN(4), r.IntN(4)
		lugCap := 0
		if lug > 0 {
			lugCap = 1 + r.IntN(4)
		}
		// Two legs a day: to work at 07:00, back at 15:00 (UTC here), +- 90 min.
		for leg, ends := range [2][2]LL{{a, b}, {b, a}} {
			pts := Route(r, ends[0], ends[1])
			km := Km(pts)
			t := len(s.Templates)
			s.Templates = append(s.Templates, Template{Driver: d, Pts: pts, Km: km, Min: max(1, int(km)),
				Layer: layer, Group: group, Radius: radius, Seats: seats, Lug: lug, LugCap: lugCap})
			base := int64(7*3600 + leg*8*3600 + (r.IntN(13)-6)*900)
			for day := range Days {
				e := Day0 + int64(day)*86400 + base
				tr := Trip{Tmpl: t, Earliest: e, Latest: e + 900, SeatsFree: seats}
				// A quarter of departures already carry one passenger.
				if seats > 1 && r.IntN(4) == 0 {
					p := s.Drivers + r.IntN(users-s.Drivers)
					tr.SeatsFree--
					s.Booked = append(s.Booked, Booking{len(s.Trips), p})
				}
				s.Trips = append(s.Trips, tr)
			}
		}
	}
	for range max(50, users/50) {
		s.Reqs = append(s.Reqs, s.Query(r))
	}
	return s
}

// Query draws one passenger search, also used for waiting requests.
func (s *Set) Query(r *rand.Rand) Req {
	// Half of searches sit on a real route, so there is something to find.
	var o, d LL
	if r.IntN(2) == 0 {
		t := s.Templates[r.IntN(len(s.Templates))]
		i := r.IntN(20)
		j := 40 + r.IntN(20)
		o, d = jitter(r, t.Pts[i], 1), jitter(r, t.Pts[j], 1)
	} else {
		o, d = s.Pair(r)
		o, d = jitter(r, o, 0.8), jitter(r, d, 0.8)
	}
	from := Day0 + int64(r.IntN(Days))*86400 + int64(6*3600+r.IntN(2)*8*3600+r.IntN(5)*900)
	q := Req{User: s.Drivers + r.IntN(len(s.Users)-s.Drivers), O: o, D: d, From: from, To: from + 7200,
		Seats: 1, Lug: r.IntN(3), Layer: 2}
	if r.IntN(10) == 0 {
		q.Seats = 2
	}
	if q.Lug > 0 {
		q.LugN = 1
	}
	switch x := r.IntN(10); {
	case x == 0:
		q.Layer = 0
	case x <= 2:
		q.Layer = 1
	}
	q.Ally = s.Users[q.User].Ally && r.IntN(3) == 0
	return q
}

// IDs: the first hex group says what the thing is, the last 12 digits say which one.
func ID(kind, i int) string { return fmt.Sprintf("%08d-0000-4000-8000-%012d", kind, i) }

const (
	KUser = 1 + iota
	KTmpl
	KTrip
	KGroup
	KVehicle
	KReq
	KRegion
)
