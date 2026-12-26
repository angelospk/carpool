package data

import (
	"bufio"
	"fmt"
	"io"
	"strings"
	"time"
)

var genders = []string{"female", "male", "non_binary"}
var lugs = []string{"none", "cabin", "suitcase", "bulky"}

func ts(t int64) string { return time.Unix(t, 0).UTC().Format(time.RFC3339) }

func line(pts []LL) string {
	p := make([]string, len(pts))
	for i, q := range pts {
		p[i] = fmt.Sprintf("%.6f %.6f", q.Lon, q.Lat)
	}
	return "SRID=4326;LINESTRING(" + strings.Join(p, ",") + ")"
}
func point(q LL) string { return fmt.Sprintf("SRID=4326;POINT(%.6f %.6f)", q.Lon, q.Lat) }

// Extra is what the real schema does not have yet (favourites, ally, layer).
const Extra = `
CREATE TABLE bench_favourites (owner_id uuid NOT NULL, other_id uuid NOT NULL, PRIMARY KEY (owner_id, other_id));
ALTER TABLE users ADD COLUMN ally boolean NOT NULL DEFAULT false;
ALTER TABLE route_templates ADD COLUMN layer smallint NOT NULL DEFAULT 2;
ALTER TABLE ride_requests ADD COLUMN layer smallint NOT NULL DEFAULT 2, ADD COLUMN ally boolean NOT NULL DEFAULT false;
`

// SQL writes the COPY stream that fills the real schema.
func (s *Set) SQL(out io.Writer) {
	w := bufio.NewWriter(out)
	defer w.Flush()
	fmt.Fprint(w, Extra)
	// Skip constraint triggers and FK checks during the load only.
	fmt.Fprintln(w, "SET session_replication_role = replica;")
	cp := func(table, cols string, f func(row func(...any))) {
		fmt.Fprintf(w, "COPY %s (%s) FROM stdin;\n", table, cols)
		f(func(v ...any) {
			for i, x := range v {
				if i > 0 {
					w.WriteByte('\t')
				}
				if x == nil {
					w.WriteString(`\N`)
				} else {
					fmt.Fprint(w, x)
				}
			}
			w.WriteByte('\n')
		})
		fmt.Fprintln(w, `\.`)
	}
	cp("regions", "id,name,boundary,fuel_price_eur", func(row func(...any)) {
		row(ID(KRegion, 0), "bench", "SRID=4326;MULTIPOLYGON(((19 34,30 34,30 42,19 42,19 34)))", 1.8)
	})
	cp("users", "id,phone,name,gender,home_region_id,women_only,date_of_birth,ally", func(row func(...any)) {
		for i, u := range s.Users {
			row(ID(KUser, i), fmt.Sprintf("+3069%08d", i), fmt.Sprintf("u%d", i), genders[u.Gender], ID(KRegion, 0), u.WomenOnly, "1990-01-01", u.Ally)
		}
	})
	cp("bench_favourites", "owner_id,other_id", func(row func(...any)) {
		for i, u := range s.Users {
			for _, f := range u.Favs {
				row(ID(KUser, i), ID(KUser, f))
			}
		}
	})
	cp("blocks", "blocker_id,blocked_id", func(row func(...any)) {
		for i, u := range s.Users {
			for _, f := range u.Blocks {
				row(ID(KUser, i), ID(KUser, f))
			}
		}
	})
	cp("groups", "id,name,join_code", func(row func(...any)) {
		for g := range s.Groups {
			row(ID(KGroup, g), fmt.Sprintf("g%d", g), fmt.Sprintf("G%07d", g))
		}
	})
	cp("group_members", "group_id,user_id,role,joined_at", func(row func(...any)) {
		for i, u := range s.Users {
			for _, g := range u.Groups {
				row(ID(KGroup, g), ID(KUser, i), "member", ts(Now-86400))
			}
		}
	})
	cp("vehicles", "id,owner_id,make,model,fuel,consumption_l_100km,consumption_source,plate", func(row func(...any)) {
		for d := range s.Drivers {
			row(ID(KVehicle, d), ID(KUser, d), "m", "m", "petrol", 6.5, "band", fmt.Sprintf("EBA%d", d))
		}
	})
	cp("driver_profiles", "user_id,car_model,car_plate,notify_radius_km", func(row func(...any)) {
		for d := range s.Drivers {
			// Both legs of a driver share one radius.
			row(ID(KUser, d), "m", fmt.Sprintf("EBA%d", d), s.Templates[2*d].Radius)
		}
	})
	cp("route_templates", "id,driver_id,origin,destination,origin_label,destination_label,route_geom,route_km,route_min,seats,osrm_data_version,vehicle_id,group_id,layer", func(row func(...any)) {
		for i, t := range s.Templates {
			var g any
			if t.Group >= 0 {
				g = ID(KGroup, t.Group)
			}
			row(ID(KTmpl, i), ID(KUser, t.Driver), point(t.Pts[0]), point(t.Pts[len(t.Pts)-1]), "a", "b", line(t.Pts), t.Km, t.Min, t.Seats, "bench", ID(KVehicle, t.Driver), g, t.Layer)
		}
	})
	cp("trip_occurrences", "id,template_id,service_date,depart_earliest,depart_latest,seats_total,seats_free,template_revision,route_geom,route_km,route_min,pricing_mode,vehicle_id,luggage,luggage_capacity", func(row func(...any)) {
		for i, tr := range s.Trips {
			t := s.Templates[tr.Tmpl]
			row(ID(KTrip, i), ID(KTmpl, tr.Tmpl), ts(tr.Earliest)[:10], ts(tr.Earliest), ts(tr.Latest), t.Seats, tr.SeatsFree, 1, line(t.Pts), t.Km, t.Min, "formula", ID(KVehicle, t.Driver), lugs[t.Lug], t.LugCap)
		}
	})
	cp("ride_requests", "id,passenger_id,origin,destination,window_start,window_end,seats,kind,luggage,luggage_count,layer,ally,created_at", func(row func(...any)) {
		for i, q := range s.Reqs {
			row(ID(KReq, i), ID(KUser, q.User), point(q.O), point(q.D), ts(q.From), ts(q.To), q.Seats, "open", lugs[q.Lug], q.LugN, q.Layer, q.Ally, ts(Now-1000000+int64(i)))
		}
	})
	// Existing passengers: request + ask + booking, as the real flow leaves them.
	n := len(s.Reqs)
	cp("ride_requests", "id,passenger_id,origin,destination,window_start,window_end,seats,kind,status", func(row func(...any)) {
		for i, b := range s.Booked {
			row(ID(KReq, n+i), ID(KUser, b.User), point(LL{26, 41}), point(LL{26.1, 41.1}), ts(Now), ts(Now+3600), 1, "open", "matched")
		}
	})
	cp("asks", "id,request_id,occurrence_id,detour_min,detour_km,pickup_point,dropoff_point,suggested_price_eur,itinerary_version,status,expires_at", func(row func(...any)) {
		for i, b := range s.Booked {
			row(ID(8, i), ID(KReq, n+i), ID(KTrip, b.Trip), 0, 0, point(LL{26, 41}), point(LL{26.1, 41.1}), 0, 0, "accepted", ts(Now+3600))
		}
	})
	cp("bookings", "id,occurrence_id,request_id,passenger_id,ask_id,seats,price_eur,pickup_point,dropoff_point", func(row func(...any)) {
		for i, b := range s.Booked {
			row(ID(9, i), ID(KTrip, b.Trip), ID(KReq, n+i), ID(KUser, b.User), ID(8, i), 1, 0, point(LL{26, 41}), point(LL{26.1, 41.1}))
		}
	})
	fmt.Fprintln(w, "SET session_replication_role = origin;\nANALYZE;")
}
