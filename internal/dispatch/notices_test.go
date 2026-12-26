package dispatch_test

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/dispatch"
	"carpool/internal/notices"
	"carpool/internal/outbox"
	"carpool/internal/store/testdb"
)

// Every notice a producer can send has to be one the dispatcher can deliver.
//
// This is the test whose absence let the app go silent. Six places queued a
// cancellation or a standing-arrangement notice; the dispatcher read a payload
// shape none of them wrote, found no recipient in it, and dead-lettered every
// one as permanently undeliverable. Each producer had a test, and each of those
// tests asserted the row had been written to the outbox. Not one of them
// carried the row the rest of the way, so the two halves of the contract drifted
// apart in silence.
//
// The table is deliberately exhaustive and checked against notices.All below:
// adding an event without writing the words somebody reads fails here rather
// than at somebody's locked phone.
func TestEveryNoticeReachesThePersonItNames(t *testing.T) {
	cases := map[notices.Event]struct {
		title string
		body  string
	}{
		notices.BookingConfirmed: {
			"Η διαδρομή σου επιβεβαιώθηκε",
			"Ο οδηγός δέχτηκε το αίτημά σου.",
		},
		notices.AskCreated: {
			"Νέο αίτημα διαδρομής",
			"Ένας επιβάτης ζητά μεταφορά, +4 λεπτά.",
		},
		notices.BookingCancelledForPassenger: {
			"Η διαδρομή ακυρώθηκε",
			"Η κράτησή σου δεν ισχύει πια. Αν το αίτημά σου ισχύει ακόμα, ψάχνουμε ήδη άλλον οδηγό.",
		},
		notices.BookingCancelledForDriver: {
			"Ακυρώθηκε μια κράτηση",
			"Ένας επιβάτης δεν θα έρθει τελικά, και η θέση είναι πάλι ελεύθερη.",
		},
		notices.DriveRetimed: {
			"Ο οδηγός είπε πότε φεύγει",
			"Άνοιξε τη διαδρομή για να δεις πότε περνά από το σημείο σου.",
		},
		notices.MeetingProposed: {
			"Ο οδηγός πρότεινε άλλο σημείο",
			"Πες ναι ή όχι για να κλείσει η θέση.",
		},
		notices.PassengerHere: {
			"Ο επιβάτης σου είναι στο σημείο",
			"Άνοιξε τη διαδρομή για να δεις ποιος και πού.",
		},
		notices.DriveNudge: {
			"2 άτομα στον δρόμο σου θέλουν να πάνε τώρα",
			"Έχεις ελεύθερες θέσεις. Πες πότε φεύγεις και τους ρωτάμε.",
		},
		notices.Announced: {
			"Από τους δικούς σου",
			"Νίκος πάει Κομοτηνή αύριο στις 08:10 και έχει 3 θέσεις. Θες μία;",
		},
		notices.WatchHit: {
			"Το ραντάρ σου βρήκε διαδρομή",
			"Άνοιξέ το για να δεις πότε.",
		},
		notices.RuleAccepted: {
			"Ο κανόνας σου είπε ναι",
			"Έχεις νέο συνεπιβάτη.",
		},
		notices.StopRequested: {
			"Ο επιβάτης σου θέλει να κατέβει",
			"Σταμάτα μόλις μπορέσεις με ασφάλεια.",
		},
		notices.DriverComing: {
			"Ο οδηγός έρχεται σε σένα",
			"Μείνε εκεί που είσαι.",
		},
		notices.DriverNotComing: {
			"Πήγαινε στο σημείο",
			"Ο οδηγός δεν θα έρθει σε σένα τελικά.",
		},
		notices.GuestWaiting: {
			"Επισκέπτης περιμένει σε στάση",
			"Άνοιξε να δεις πού πάει και αν τον παίρνεις.",
		},
		notices.GuestCancelled: {
			"Ο επισκέπτης δεν θα έρθει",
			"Η θέση είναι πάλι ελεύθερη.",
		},
	}

	for _, event := range notices.All() {
		if _, ok := cases[event]; !ok {
			t.Fatalf("%s can be sent and nobody wrote what it says", event)
		}
	}
	if len(cases) != len(notices.All()) {
		t.Fatalf("the table has %d events, notices.All has %d", len(cases), len(notices.All()))
	}

	for event, want := range cases {
		t.Run(string(event), func(t *testing.T) {
			pool, snd, recipient := newRouter(t)
			addToken(t, pool, recipient, "phone", false)

			resource := uuid.New()
			if event == notices.DriveNudge {
				// Checked again at delivery, so it has to be about a real
				// departure that still has room.
				resource = seedDeparture(t, pool, recipient)
			}
			if event == notices.GuestWaiting {
				// Checked again at delivery too, against a real request.
				resource = seedGuest(t, pool, recipient)
			}
			msg, err := build(event, recipient, resource)
			if err != nil {
				t.Fatalf("building the notice: %v", err)
			}

			r := dispatch.NewRouter(pool, clk, snd, noAsk)
			if err := r.Handle(context.Background(), msg); err != nil {
				t.Fatalf("Handle: %v", err)
			}

			if len(snd.sent) != 1 {
				t.Fatalf("delivered %d notifications, want exactly one", len(snd.sent))
			}
			got := snd.sent[0]
			if got.Token != "phone" {
				t.Errorf("delivered to %q", got.Token)
			}
			if got.Title != want.title || got.Body != want.body {
				t.Errorf("said %q / %q, want %q / %q", got.Title, got.Body, want.title, want.body)
			}
			// The key travels so the app can ignore a notice it has already
			// acted on, and the resource so it can open the right screen.
			if got.Data["idempotency_key"] != msg.IdempotencyKey {
				t.Errorf("carried key %v, want %q", got.Data["idempotency_key"], msg.IdempotencyKey)
			}
			// An announcement names no row: the app opens on the message.
			// A guest is no booking either: the departure is checked end to
			// end in the api package.
			if event == notices.Announced || event == notices.GuestWaiting || event == notices.GuestCancelled {
				return
			}
			var field string
			switch event {
			case notices.BookingCancelledForPassenger, notices.BookingCancelledForDriver, notices.DriveRetimed,
				notices.PassengerHere, notices.BookingConfirmed,
				notices.StopRequested, notices.DriverComing, notices.DriverNotComing:
				field = "booking_id"
			case notices.DriveNudge:
				field = "occurrence_id"
			case notices.AskCreated, notices.RuleAccepted:
				field = "ask_id"
			case notices.WatchHit:
				field = "occurrence_id"
			case notices.MeetingProposed:
				field = "request_id"
			}
			if got.Data[field] != resource.String() {
				t.Errorf("carried %s %v, want %s", field, got.Data[field], resource)
			}
			// And nothing else. An id the event does not use has to be absent
			// rather than present and zero, or the app follows it to a booking
			// that was never made. The four booking events are the exception
			// since they became one contract: every id is present, "" when the
			// event has none, which TestTheBookingNoticesReachTheDeviceAsOneContract
			// checks exactly.
			switch event {
			case notices.BookingConfirmed, notices.AskCreated, notices.MeetingProposed,
				notices.BookingCancelledForPassenger, notices.BookingCancelledForDriver,
				notices.StopRequested, notices.DriverComing, notices.DriverNotComing:
				return
			}
			for _, absent := range []string{"booking_id", "ask_id", "occurrence_id"} {
				if _, ok := got.Data[absent]; ok && absent != field {
					t.Errorf("carried %s %v, which this event has none of", absent, got.Data[absent])
				}
			}
		})
	}
}

func build(event notices.Event, recipient, resource uuid.UUID) (outbox.Message, error) {
	switch event {
	case notices.BookingCancelledForPassenger, notices.BookingCancelledForDriver:
		return notices.BookingCancelled(event, recipient, resource)
	case notices.BookingConfirmed:
		return notices.Confirmation(recipient, resource, uuid.New(), uuid.New())
	case notices.AskCreated:
		return notices.Ask(recipient, resource, uuid.New(), uuid.New(), 4, false)
	case notices.DriveRetimed:
		return notices.Retimed(recipient, resource, time.Date(2026, time.July, 30, 7, 0, 0, 0, time.UTC))
	case notices.DriveNudge:
		return notices.Nudge(recipient, resource, 2)
	case notices.PassengerHere:
		return notices.Here(recipient, resource)
	case notices.StopRequested, notices.DriverComing, notices.DriverNotComing:
		return notices.OnTrip(event, recipient, resource, uuid.New(), string(event)+":"+resource.String())
	case notices.MeetingProposed:
		return notices.Proposal(recipient, uuid.New(), resource)
	case notices.WatchHit:
		return notices.Watch(recipient, uuid.New(), resource)
	case notices.RuleAccepted:
		return notices.RuleSaidYes(recipient, resource)
	case notices.Announced:
		return notices.Announce(recipient, resource,
			"Νίκος πάει Κομοτηνή αύριο στις 08:10 και έχει 3 θέσεις. Θες μία;")
	case notices.GuestWaiting:
		return notices.Waiting(recipient, resource, uuid.New())
	case notices.GuestCancelled:
		return notices.GuestGone(recipient, resource, uuid.New())
	}
	return outbox.Message{}, errors.New("no builder for " + string(event))
}

// A notice queued before the standing-arrangement, weekend-plan and driver-offer
// features were removed is still in the outbox when this version starts. It must
// not crash the dispatcher or reach anybody: it is dead-lettered as permanent,
// and the log names it.
func TestANoticeOfARemovedFeatureIsDroppedNotDelivered(t *testing.T) {
	for _, event := range []string{
		"arrangement_requested", "arrangement_approved", "arrangement_declined",
		"arrangement_cancelled", "weekend_ask", "driver_offer",
	} {
		t.Run(event, func(t *testing.T) {
			pool, snd, recipient := newRouter(t)
			addToken(t, pool, recipient, "phone", false)
			raw, err := json.Marshal(map[string]any{
				"version": "1", "event": event, "recipient_id": recipient,
				"arrangement_id": uuid.New(), "plan_id": uuid.New(), "ask_id": uuid.New(),
				"driver": "Μαρία", "day": "την Παρασκευή",
			})
			if err != nil {
				t.Fatalf("marshalling: %v", err)
			}

			r := dispatch.NewRouter(pool, clk, snd, noAsk)
			err = r.Handle(context.Background(), outbox.Message{
				Kind: "push", Payload: raw, IdempotencyKey: event + ":old"})

			if !errors.Is(err, outbox.ErrPermanent) {
				t.Fatalf("Handle returned %v, want a permanent failure", err)
			}
			if len(snd.sent) != 0 {
				t.Errorf("it was delivered anyway: %v", snd.sent)
			}
		})
	}
}

// A notice nothing knows how to say must fail loudly and by name.
//
// Loudly, because the alternative — logging and calling it delivered — is how
// this whole class of bug stays invisible: a version skew between a producer
// and a dispatcher would then look exactly like a quiet day. The dead-lettered
// row keeps its payload, so it can be read and replayed by hand afterwards.
func TestANoticeNobodyCanSayIsRefusedByName(t *testing.T) {
	pool, snd, recipient := newRouter(t)
	addToken(t, pool, recipient, "phone", false)

	raw, err := json.Marshal(map[string]any{
		"event": "somebody_added_this_later", "recipient_id": recipient,
	})
	if err != nil {
		t.Fatalf("marshalling: %v", err)
	}

	r := dispatch.NewRouter(pool, clk, snd, noAsk)
	err = r.Handle(context.Background(), outbox.Message{
		Kind: "push", Payload: raw, IdempotencyKey: "later:1"})

	if !errors.Is(err, outbox.ErrPermanent) {
		t.Fatalf("Handle returned %v, want a permanent failure", err)
	}
	if err == nil || !strings.Contains(err.Error(), "somebody_added_this_later") {
		t.Errorf("the failure does not name the event: %v", err)
	}
	if len(snd.sent) != 0 {
		t.Errorf("it was delivered to somebody anyway: %v", snd.sent)
	}
}

// A notice that names an event but nobody to send it to is the failure the old
// code produced for every cancellation. It has to be refused rather than
// guessed at from whatever other ids are lying around in the payload.
func TestANoticeThatNamesNobodyIsRefusedRatherThanGuessedAt(t *testing.T) {
	pool, snd, driverID := newRouter(t)
	addToken(t, pool, driverID, "phone", false)

	// A recipient the JSON simply does not carry, alongside an id that the
	// older, shape-guessing code would happily have delivered on.
	raw, err := json.Marshal(map[string]any{
		"event": notices.BookingCancelledForDriver, "booking_id": uuid.New(),
		"passenger_id": driverID,
	})
	if err != nil {
		t.Fatalf("marshalling: %v", err)
	}

	r := dispatch.NewRouter(pool, clk, snd, noAsk)
	err = r.Handle(context.Background(), outbox.Message{
		Kind: "push", Payload: raw, IdempotencyKey: "nobody:1"})

	if !errors.Is(err, outbox.ErrPermanent) {
		t.Fatalf("Handle returned %v, want a permanent failure", err)
	}
	if len(snd.sent) != 0 {
		t.Errorf("it was delivered to somebody anyway: %v", snd.sent)
	}
}

// The two notices that predate the envelope still work, because outbox rows
// written by the version running before a deploy are still in the table when
// the version after it starts reading them.
func TestTheNoticesThatPredateTheEnvelopeStillArrive(t *testing.T) {
	pool, snd, userID := newRouter(t)
	addToken(t, pool, userID, "phone", false)
	r := dispatch.NewRouter(pool, clk, snd, noAsk)

	confirmed, err := json.Marshal(map[string]any{
		"booking_id": uuid.New(), "passenger_id": userID})
	if err != nil {
		t.Fatalf("marshalling: %v", err)
	}
	for _, m := range []outbox.Message{
		askMessage(t, userID),
		{Kind: "push", Payload: confirmed, IdempotencyKey: "booking_confirmed:1"},
	} {
		if err := r.Handle(context.Background(), m); err != nil {
			t.Fatalf("Handle %s: %v", m.IdempotencyKey, err)
		}
	}
	if len(snd.sent) != 2 {
		t.Fatalf("delivered %d of the two older notices", len(snd.sent))
	}
	for _, n := range snd.sent {
		if n.Title == "" || n.Body == "" {
			t.Errorf("%q arrived with nothing written on it", n.Data["idempotency_key"])
		}
	}
}

// seedDeparture is one departure of the recipient's, leaving tomorrow with
// three free seats.
func seedDeparture(t *testing.T, pool *pgxpool.Pool, driver uuid.UUID) uuid.UUID {
	t.Helper()
	ctx := context.Background()
	if _, err := pool.Exec(ctx, `INSERT INTO driver_profiles (user_id, car_model, car_plate)
		VALUES ($1, 'Yaris', 'ΑΒΓ-1234') ON CONFLICT DO NOTHING`, driver); err != nil {
		t.Fatalf("seeding a driver: %v", err)
	}
	testdb.GiveEveryDriverACar(t, pool)
	var id uuid.UUID
	err := pool.QueryRow(ctx, `
		WITH t AS (
			INSERT INTO route_templates (driver_id, vehicle_id, origin, destination, origin_label,
				destination_label, route_geom, route_km, route_min, seats, osrm_data_version, nudge_when_leaving)
			VALUES ($1, (SELECT id FROM vehicles WHERE owner_id = $1 AND is_default),
				ST_SetSRID(ST_MakePoint(25.80,40.85),4326), ST_SetSRID(ST_MakePoint(26.00,40.85),4326),
				'A','B', ST_GeomFromText('LINESTRING(25.80 40.85, 26.00 40.85)',4326), 17, 20, 3, 'test', true)
			RETURNING id, vehicle_id)
		INSERT INTO trip_occurrences (template_id, vehicle_id, service_date, depart_earliest, depart_latest,
			seats_total, seats_free, template_revision, route_geom, route_km, route_min, pricing_mode)
		SELECT t.id, t.vehicle_id, $2::timestamptz::date, $2::timestamptz, $3, 3, 3, 1,
			ST_GeomFromText('LINESTRING(25.80 40.85, 26.00 40.85)',4326), 17, 20, 'formula'
		  FROM t RETURNING id`, driver, clk.Now().Add(24*time.Hour), clk.Now().Add(25*time.Hour)).Scan(&id)
	if err != nil {
		t.Fatalf("seeding a departure: %v", err)
	}
	// And somebody on the road, ready before the car comes.
	if _, err := pool.Exec(ctx, `
		WITH p AS (
			INSERT INTO users (date_of_birth, phone, name, home_region_id)
			SELECT DATE '1990-01-01', '+3069' || lpad((floor(random()*100000000))::bigint::text, 8, '0'),
			       'Επιβάτης', home_region_id FROM users WHERE id = $1
			RETURNING id)
		INSERT INTO ride_requests (passenger_id, origin, destination, window_start, window_end,
			seats, kind, status)
		SELECT p.id, ST_SetSRID(ST_MakePoint(25.82,40.851),4326), ST_SetSRID(ST_MakePoint(25.98,40.851),4326),
		       $2, $3, 1, 'open', 'open' FROM p`,
		driver, clk.Now().Add(23*time.Hour), clk.Now().Add(26*time.Hour)); err != nil {
		t.Fatalf("seeding a passenger: %v", err)
	}
	return id
}

// A nudge that sat in the outbox while the car filled up is not sent.
func TestANudgeThatIsNoLongerTrueIsNotSent(t *testing.T) {
	pool, snd, driver := newRouter(t)
	addToken(t, pool, driver, "phone", false)
	occ := seedDeparture(t, pool, driver)
	msg, err := notices.Nudge(driver, occ, 2)
	if err != nil {
		t.Fatalf("Nudge: %v", err)
	}
	if _, err := pool.Exec(context.Background(),
		`UPDATE trip_occurrences SET seats_free = 0 WHERE id = $1`, occ); err != nil {
		t.Fatalf("filling the car: %v", err)
	}
	if err := dispatch.NewRouter(pool, clk, snd, noAsk).Handle(context.Background(), msg); err != nil {
		t.Fatalf("Handle: %v", err)
	}
	if len(snd.sent) != 0 {
		t.Fatalf("sent %d notifications about a full car", len(snd.sent))
	}
}

// Nor one whose waiting passengers have gone, or whose driver turned it off.
func TestANudgeIsNotSentOnceNobodyIsWaitingOrTheDriverOptedOut(t *testing.T) {
	for name, undo := range map[string]string{
		"nobody waiting": `UPDATE ride_requests SET status = 'cancelled'`,
		"opted out":      `UPDATE route_templates SET nudge_when_leaving = false`,
	} {
		t.Run(name, func(t *testing.T) {
			pool, snd, driver := newRouter(t)
			addToken(t, pool, driver, "phone", false)
			occ := seedDeparture(t, pool, driver)
			msg, err := notices.Nudge(driver, occ, 1)
			if err != nil {
				t.Fatalf("Nudge: %v", err)
			}
			if _, err := pool.Exec(context.Background(), undo); err != nil {
				t.Fatalf("arranging: %v", err)
			}
			if err := dispatch.NewRouter(pool, clk, snd, noAsk).Handle(context.Background(), msg); err != nil {
				t.Fatalf("Handle: %v", err)
			}
			if len(snd.sent) != 0 {
				t.Fatalf("sent %d", len(snd.sent))
			}
		})
	}
}

// seedGuest is one request at a stop that the recipient could take.
func seedGuest(t *testing.T, pool *pgxpool.Pool, driver uuid.UUID) uuid.UUID {
	t.Helper()
	ctx := context.Background()
	ride := seedDeparture(t, pool, driver)
	if _, err := pool.Exec(ctx, `INSERT INTO user_privacy (user_id, seen_layer) VALUES ($1, 4)
		ON CONFLICT (user_id) DO UPDATE SET seen_layer = 4`, driver); err != nil {
		t.Fatalf("opening the driver to guests: %v", err)
	}
	var id uuid.UUID
	err := pool.QueryRow(ctx, `
		WITH s AS (INSERT INTO guest_stops (slug, label, latitude, longitude)
		           VALUES ('here', 'Στάση', 40.85, 25.80) RETURNING id)
		INSERT INTO guest_requests (token_hash, code_hash, stop_id, seats, ride_id, created_at, expires_at)
		SELECT '\x01', '\x02', s.id, 1, $1, $2::timestamptz, $2::timestamptz + interval '48 hours' FROM s
		RETURNING id`, ride, clk.Now()).Scan(&id)
	if err != nil {
		t.Fatalf("seeding a guest: %v", err)
	}
	return id
}
