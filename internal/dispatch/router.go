// Package dispatch routes outbox messages to the effects that carry them out.
//
// It sits above both outbox and push so neither has to know about the other:
// push classifies its own failures using outbox's sentinel, and outbox stays a
// generic queue.
package dispatch

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/clock"
	"carpool/internal/guest"
	"carpool/internal/match"
	"carpool/internal/notices"
	"carpool/internal/outbox"
	"carpool/internal/push"
	"carpool/internal/radar"
)

// Router dispatches an outbox message to the right effect based on its kind.
type Router struct {
	pool  *pgxpool.Pool
	clock clock.Clock
	push  push.Sender
	// AskNext is called for 'ask_next' messages to approach the next driver.
	// It is a function rather than an interface to avoid an import cycle with
	// the asks package.
	askNext func(ctx context.Context, requestID uuid.UUID) error
}

// NewRouter returns a handler covering every message kind the system enqueues.
//
// A nil askNext is a wiring fault, and it is refused here rather than at
// delivery time: a router that discovers it at delivery time can only either
// dead-letter the ask — destroying it, when a restart would have fixed the
// worker — or retry a message no retry can help.
func NewRouter(pool *pgxpool.Pool, c clock.Clock, sender push.Sender, askNext func(context.Context, uuid.UUID) error) *Router {
	if askNext == nil {
		panic("dispatch: NewRouter needs an ask_next handler")
	}
	return &Router{pool: pool, clock: c, push: sender, askNext: askNext}
}

// Handle performs the effect a message describes.
func (r *Router) Handle(ctx context.Context, m outbox.Message) error {
	switch m.Kind {
	case "push":
		return r.handlePush(ctx, m)
	case "ask_next":
		return r.handleAskNext(ctx, m)
	case "wake_waiting":
		return r.handleWake(ctx, m)
	case "reopen_request":
		return r.handleReopen(ctx, m)
	default:
		// An unknown kind will never become known by retrying.
		return fmt.Errorf("%w: unknown outbox kind %q", outbox.ErrPermanent, m.Kind)
	}
}

// pushPayload covers the fields a push-kind message may carry.
//
// Two shapes arrive here. One says what happened — see internal/notices — and
// is the only shape anything new may write. The other says nothing and leaves
// the recipient to be inferred from which ids are present; it is what the two
// oldest producers write, and it is read here so that a row queued by the
// version running before a deploy is still deliverable by the version after it.
type pushPayload struct {
	Version     string        `json:"version"`
	Event       notices.Event `json:"event"`
	RecipientID uuid.UUID     `json:"recipient_id"`
	RequestID   *uuid.UUID    `json:"request_id"`
	TraceID     *uuid.UUID    `json:"trace_id"`

	AskID       *uuid.UUID `json:"ask_id"`
	DriverID    *uuid.UUID `json:"driver_id"`
	PassengerID *uuid.UUID `json:"passenger_id"`
	BookingID   *uuid.UUID `json:"booking_id"`
	DetourMin   float64    `json:"detour_min"`

	OccurrenceID *uuid.UUID `json:"occurrence_id"`
	GuestID      *uuid.UUID `json:"guest_id"`
	Count        int        `json:"count"`
	// Drive marks an offer on a drive, which is answered from the
	// notification itself.
	Drive bool `json:"drive"`
	// Text is the body of an announcement.
	Text string `json:"text"`
}

// retiredEvents are the notices of the three features removed in December 2026:
// standing arrangements, weekend plans and drivers' offers to waiting
// passengers. Rows carrying them may still sit in the outbox.
var retiredEvents = map[notices.Event]bool{
	"arrangement_requested": true,
	"arrangement_approved":  true,
	"arrangement_declined":  true,
	"arrangement_cancelled": true,
	"weekend_ask":           true,
	"driver_offer":          true,
}

// DriveOfferCategory is the set of buttons the app registers for an offer on a
// drive: «Πάρ' τον», which opens the app on the offer and accepts it, and
// «Όχι». The app and this name have to agree.
const DriveOfferCategory = "drive_offer"

// What the router returns for a provider failure in place of the provider's own
// error, whose text can quote the device token. The permanent one keeps
// outbox.ErrPermanent in its chain, so the dispatcher's retry-or-dead-letter
// decision is the one the provider's error would have produced.
var (
	errPushFailed   = errors.New("dispatch: the push provider failed to deliver")
	errPushRejected = fmt.Errorf("%w: the push provider rejected the notification", outbox.ErrPermanent)
)

func (r *Router) handlePush(ctx context.Context, m outbox.Message) error {
	var p pushPayload
	if err := json.Unmarshal(m.Payload, &p); err != nil {
		return fmt.Errorf("%w: undecodable push payload: %v", outbox.ErrPermanent, err)
	}

	// A notice for a feature that no longer exists was queued before the
	// feature was removed. Nobody can act on it, so it is dead-lettered with
	// its payload and says so, rather than reported as an event nobody wrote
	// words for.
	if retiredEvents[p.Event] {
		slog.Warn("push.retired_event_dropped", "event", string(p.Event), "key", m.IdempotencyKey)
		return fmt.Errorf("%w: the %q notice belongs to a removed feature", outbox.ErrPermanent, p.Event)
	}

	p.upgradeLegacy()
	if err := r.fillTrip(ctx, &p); err != nil {
		return err
	}

	recipient, title, body, err := p.notification()
	if err != nil {
		// Permanent, and it names what it could not say. The alternative —
		// logging it and reporting success — is precisely how this went unseen:
		// a producer and a dispatcher that disagree then look exactly like a
		// quiet week. The dead-lettered row keeps its payload, so what was lost
		// can be read afterwards and sent by hand.
		return fmt.Errorf("%w: %v", outbox.ErrPermanent, err)
	}

	// A nudge says a driver has a free seat and has not yet said when they
	// leave. It may sit in the outbox, or be retried, while either stops being
	// true, and then it is not sent: telling somebody with a full car that
	// people are waiting for it is noise they learn to ignore.
	if p.Event == notices.DriveNudge {
		still, err := r.nudgeStillTrue(ctx, *p.OccurrenceID)
		if err != nil {
			return err
		}
		if !still {
			slog.Info("dropping a nudge that is no longer true", p.logArgs(m.IdempotencyKey)...)
			return nil
		}
	}

	// Somebody at a stop may have gone, or been taken, while this waited.
	if p.Event == notices.GuestWaiting {
		still, err := guest.Waiting(ctx, r.pool, *p.GuestID, recipient, r.clock.Now())
		if err != nil {
			return fmt.Errorf("dispatch: checking a guest still waits: %w", err)
		}
		if !still {
			slog.Info("dropping a guest notice that is no longer true", p.logArgs(m.IdempotencyKey)...)
			return nil
		}
	}

	// A question the driver's own rules have answered is not asked.
	if p.Event == notices.AskCreated && p.AskID != nil {
		drop, err := r.answeredByRule(ctx, *p.AskID)
		if drop || err != nil {
			return err
		}
	}

	tokens, err := r.tokensFor(ctx, recipient)
	if err != nil {
		return err
	}
	if len(tokens) == 0 {
		// Nothing to deliver to. Retrying will not conjure a device; the user
		// reconciles over REST when they next open the app. It is not success
		// either, and the log says so under its own name: a booking confirmation
		// nobody could be told about must not read like one the provider took.
		slog.Warn("push.no_token", append(p.logArgs(m.IdempotencyKey), "recipient_id", recipient)...)
		return nil
	}

	// The idempotency key travels with the notification so the app can
	// deduplicate a push it has already acted on, and the id of whatever it is
	// about so the app can open that rather than the front page.
	data := map[string]any{"idempotency_key": m.IdempotencyKey}
	if p.hasContract() {
		// The four booking events are one contract: every id is present, as a
		// string, and "" where the event has none. The app switches on the
		// event and reads the ids it needs, with nothing to test for absence.
		data["version"] = "1"
		data["event"] = string(p.Event)
		data["request_id"] = idString(p.RequestID)
		data["ask_id"] = idString(p.AskID)
		data["booking_id"] = idString(p.BookingID)
		data["occurrence_id"] = idString(p.OccurrenceID)
		data["trace_id"] = p.trace()
	} else {
		if p.AskID != nil {
			data["ask_id"] = p.AskID.String()
		}
		if p.BookingID != nil {
			data["booking_id"] = p.BookingID.String()
		}
		if p.OccurrenceID != nil {
			data["occurrence_id"] = p.OccurrenceID.String()
		}
	}
	logArgs := p.logArgs(m.IdempotencyKey)

	// One message fans out to every device the user has, and the devices fail
	// independently. The two kinds of failure are kept apart because joining
	// them would let one device's permanent rejection carry ErrPermanent into
	// the aggregate, and the dispatcher would dead-letter the message — losing
	// the notification for a device that had merely timed out.
	var transient, permanent error
	for _, token := range tokens {
		n := push.Notification{Token: token, Title: title, Body: body, Data: data}
		if p.Event == notices.AskCreated && p.Drive {
			n.CategoryID = DriveOfferCategory
		}
		err := r.push.Send(ctx, n)
		switch {
		case err == nil:
			// The provider took it, so this device is real and somebody is
			// carrying it. Recorded because the retention rule ages tokens by
			// last use, and a use nobody writes down is a device that looks
			// abandoned — the rule would then quietly stop notifications for
			// people who use the app daily.
			//
			// GREATEST so the write is monotonic: two deliveries finishing out
			// of order must not move the timestamp backwards.
			//
			// A failure here is logged and not returned. The notification was
			// delivered; turning a bookkeeping error into a retry would send it
			// twice, and the cost of losing one such write is that a live token
			// looks a few hours staler than it is against a two-year cutoff.
			slog.Info("push.provider_accepted", logArgs...)
			if _, dbErr := r.pool.Exec(ctx,
				`UPDATE push_tokens
				    SET last_used_at = GREATEST($2, COALESCE(last_used_at, $2))
				  WHERE token = $1`,
				token, r.clock.Now()); dbErr != nil {
				slog.Warn("recording push token use", "error", dbErr)
			}
		case errors.Is(err, push.ErrDeviceNotRegistered):
			// Prune the dead token, but do not fail the message: the user's
			// other devices may have received it.
			slog.Warn("push.provider_rejected", append(logArgs, "reason", "device_not_registered")...)
			if _, dbErr := r.pool.Exec(ctx,
				`UPDATE push_tokens SET disabled_at = $2 WHERE token = $1`,
				token, r.clock.Now()); dbErr != nil {
				// Not merely a logging matter: reporting success would mark the
				// message delivered while the dead token stays live, and every
				// later notification for this user would burn on it.
				transient = errors.Join(transient, fmt.Errorf("dispatch: retiring a dead push token: %w", dbErr))
			}
		case errors.Is(err, outbox.ErrPermanent):
			slog.Warn("push.provider_rejected", append(logArgs, "reason", "permanent")...)
			permanent = errPushRejected
		default:
			transient = errors.Join(transient, errPushFailed)
		}
	}

	// A device that can still be reached outranks one that cannot. Retrying
	// costs the reachable devices a duplicate, which the app drops on the
	// idempotency key; dead-lettering costs them the notification outright.
	//
	// Neither provider error is returned, or logged, as text: a provider's
	// message can carry the device token, and the outbox logs whatever this
	// returns and stores it in last_error. What comes back says which kind of
	// failure it was, which is all the outbox acts on, and the log lines above
	// name what happened rather than quoting it.
	if transient != nil {
		slog.Warn("push.retry_scheduled", append(logArgs, "gave_up_on_other_device", permanent != nil)...)
		return transient
	}
	return permanent
}

// notification picks the recipient and copy for an event.
// notification works out who is told and what they read.
//
// An event, when there is one, is the whole answer and the payload is never
// second-guessed from the ids around it: a notice that says what happened and
// carries no recipient is a broken notice, not an invitation to deliver it to
// whoever else is named. Guessing is what the two shapes below do, and it is
// kept only for the rows written before there was anything better.
func (p pushPayload) notification() (recipient uuid.UUID, title, body string, err error) {
	if p.Event == "" {
		return uuid.Nil, "", "", errors.New("push payload names neither an event nor a recipient")
	}

	// What the words are is decided before the payload is checked to be
	// complete, so that an event nobody has written words for is reported as
	// exactly that rather than as a missing field.
	title, body, ok := say(p.Event, p.Count)
	if ok && p.Event == notices.Announced {
		body = p.Text
	}
	if ok && p.Event == notices.AskCreated {
		if p.Drive {
			// Read at a glance, in a car: who is where costs what, and what
			// the two buttons do. No name and no place on a lock screen.
			title, body = fmt.Sprintf("Επιβάτης στον δρόμο σου · +%.0f′", p.DetourMin),
				"«Πάρ' τον» βάζει στάση στον χάρτη σου. Αν δεν απαντήσεις, δεν γίνεται τίποτα."
		} else {
			body = fmt.Sprintf("Ένας επιβάτης ζητά μεταφορά, +%.0f λεπτά.", p.DetourMin)
		}
	}
	if !ok {
		return uuid.Nil, "", "", fmt.Errorf("nothing to say for event %q", p.Event)
	}
	if err := (notices.Payload{
		Event: p.Event, RecipientID: p.RecipientID,
		RequestID: p.RequestID, BookingID: p.BookingID, OccurrenceID: p.OccurrenceID, AskID: p.AskID, Count: p.Count,
		GuestID: p.GuestID,
		Text:    p.Text,
	}).Validate(); err != nil {
		return uuid.Nil, "", "", err
	}
	return p.RecipientID, title, body, nil
}

// upgradeLegacy gives the two shapes that predate the event envelope the event
// they always meant, so one code path reads old and new rows. Which of the two
// it was is told by the ids it carries, as it always was; nothing new is ever
// written in that shape.
func (p *pushPayload) upgradeLegacy() {
	if p.Event != "" {
		return
	}
	switch {
	case p.BookingID != nil && p.PassengerID != nil:
		p.Event, p.RecipientID = notices.BookingConfirmed, *p.PassengerID
	case p.AskID != nil && p.DriverID != nil:
		p.Event, p.RecipientID = notices.AskCreated, *p.DriverID
	}
}

// hasContract reports whether the event is one of those that reach the phone
// as the single booking contract.
func (p pushPayload) hasContract() bool {
	switch p.Event {
	case notices.AskCreated, notices.BookingConfirmed, notices.MeetingProposed,
		notices.BookingCancelledForPassenger, notices.BookingCancelledForDriver,
		notices.StopRequested, notices.DriverComing, notices.DriverNotComing,
		notices.GuestWaiting, notices.GuestCancelled:
		return true
	}
	return false
}

// fillTrip completes a booking notice that names less than the contract asks
// for. A row queued by the version before this one, or by a producer that holds
// only the booking, names the booking or the ask and not the departure or the
// request; both are read from the row it points at, so the phone is never sent
// a notice it cannot open.
//
// A row that is gone is not an error: the notice is still worth sending, and
// the app resolves what it points at against the server when it is tapped.
func (r *Router) fillTrip(ctx context.Context, p *pushPayload) error {
	if !p.hasContract() || (p.OccurrenceID != nil && p.TraceID != nil) {
		return nil
	}
	var query string
	var id uuid.UUID
	switch {
	case p.BookingID != nil:
		query, id = `SELECT occurrence_id, request_id FROM bookings WHERE id = $1`, *p.BookingID
	case p.AskID != nil:
		query, id = `SELECT occurrence_id, request_id FROM asks WHERE id = $1`, *p.AskID
	default:
		return nil
	}
	var occurrence uuid.UUID
	var request *uuid.UUID
	err := r.pool.QueryRow(ctx, query, id).Scan(&occurrence, &request)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("dispatch: completing a notice from its booking: %w", err)
	}
	if p.OccurrenceID == nil {
		p.OccurrenceID = &occurrence
	}
	if p.RequestID == nil {
		p.RequestID = request
	}
	// A producer that held only the booking wrote the booking as the trace. Once
	// the request is known the booking is followed by it, as it is everywhere
	// else; leaving it would split one story across two ids.
	if p.RequestID != nil {
		p.TraceID = p.RequestID
	}
	return nil
}

// trace is the id one booking's story is followed by in the logs: the request
// that began it, or the booking or ask when there was no request.
func (p pushPayload) trace() string {
	for _, id := range []*uuid.UUID{p.TraceID, p.RequestID, p.BookingID, p.AskID} {
		if id != nil {
			return id.String()
		}
	}
	return ""
}

func idString(id *uuid.UUID) string {
	if id == nil {
		return ""
	}
	return id.String()
}

// logArgs are the fields every push log line carries, so a booking can be
// followed from the producer's log to this one by any of its ids. Ids only:
// never a token, a phone, a name or the words of the notice.
func (p pushPayload) logArgs(key string) []any {
	return []any{
		"event", string(p.Event), "key", key,
		"request_id", idString(p.RequestID), "ask_id", idString(p.AskID),
		"booking_id", idString(p.BookingID), "occurrence_id", idString(p.OccurrenceID),
		"trace_id", p.trace(),
	}
}

// say is the app's whole vocabulary: every event, and the words somebody reads
// on a lock screen because of it.
//
// A cancellation says what is true for whoever is reading it and does not
// account for itself. The same fact reaches a passenger whether the driver
// called the trip off, closed their account or was suspended, and only the
// first of those is the driver's doing — so none of the three is claimed.
func say(event notices.Event, count int) (title, body string, ok bool) {
	switch event {
	case notices.BookingConfirmed:
		return "Η διαδρομή σου επιβεβαιώθηκε", "Ο οδηγός δέχτηκε το αίτημά σου.", true
	case notices.AskCreated:
		// The body names the detour, which only the payload knows: see
		// notification.
		return "Νέο αίτημα διαδρομής", "", true
	case notices.MeetingProposed:
		return "Ο οδηγός πρότεινε άλλο σημείο",
			"Πες ναι ή όχι για να κλείσει η θέση.", true
	case notices.WatchHit:
		return "Το ραντάρ σου βρήκε διαδρομή", "Άνοιξέ το για να δεις πότε.", true
	case notices.RuleAccepted:
		return "Ο κανόνας σου είπε ναι", "Έχεις νέο συνεπιβάτη.", true
	case notices.Announced:
		// The body is the sender's message, which only the payload has.
		return "Από τους δικούς σου", "", true
	case notices.StopRequested:
		return "Ο επιβάτης σου θέλει να κατέβει",
			"Σταμάτα μόλις μπορέσεις με ασφάλεια.", true
	case notices.DriverComing:
		return "Ο οδηγός έρχεται σε σένα", "Μείνε εκεί που είσαι.", true
	case notices.DriverNotComing:
		return "Πήγαινε στο σημείο", "Ο οδηγός δεν θα έρθει σε σένα τελικά.", true
	case notices.GuestWaiting:
		// No name and no place: this is read on a lock screen.
		return "Επισκέπτης περιμένει σε στάση", "Άνοιξε να δεις πού πάει και αν τον παίρνεις.", true
	case notices.GuestCancelled:
		return "Ο επισκέπτης δεν θα έρθει", "Η θέση είναι πάλι ελεύθερη.", true
	case notices.PassengerHere:
		return "Ο επιβάτης σου είναι στο σημείο",
			"Άνοιξε τη διαδρομή για να δεις ποιος και πού.", true
	case notices.DriveRetimed:
		return "Ο οδηγός είπε πότε φεύγει",
			"Άνοιξε τη διαδρομή για να δεις πότε περνά από το σημείο σου.", true
	case notices.DriveNudge:
		title := "Κάποιος στον δρόμο σου θέλει να πάει τώρα"
		if count > 1 {
			title = fmt.Sprintf("%d άτομα στον δρόμο σου θέλουν να πάνε τώρα", count)
		}
		return title,
			"Έχεις ελεύθερες θέσεις. Πες πότε φεύγεις και τους ρωτάμε.", true
	case notices.BookingCancelledForPassenger:
		// The second sentence is true whichever of the three it was: each of
		// them puts the passenger's request back in the queue if it came from
		// one. It is conditional because a seat from a standing arrangement
		// (removed, but old ones still exist) had no request behind it, and a
		// lock screen cannot tell the two apart.
		return "Η διαδρομή ακυρώθηκε",
			"Η κράτησή σου δεν ισχύει πια. Αν το αίτημά σου ισχύει ακόμα, ψάχνουμε ήδη άλλον οδηγό.", true
	case notices.BookingCancelledForDriver:
		return "Ακυρώθηκε μια κράτηση",
			"Ένας επιβάτης δεν θα έρθει τελικά, και η θέση είναι πάλι ελεύθερη.", true
	default:
		return "", "", false
	}
}

// nudgeStillTrue is the nudge job's own test, asked again at delivery: the
// driver still wants it, the departure still has a free seat and no minute,
// and somebody is still ready for it.
func (r *Router) nudgeStillTrue(ctx context.Context, occurrenceID uuid.UUID) (bool, error) {
	now := r.clock.Now()
	var still bool
	err := r.pool.QueryRow(ctx, `
		SELECT o.status = 'scheduled' AND o.drive_set_at IS NULL AND o.depart_earliest > $2
		       AND t.nudge_when_leaving AND NOT d.notifications_muted
		       AND o.seats_free > 0
		  FROM trip_occurrences o
		  JOIN route_templates t ON t.id = o.template_id
		  JOIN driver_profiles d ON d.user_id = t.driver_id
		 WHERE o.id = $1`, occurrenceID, now).Scan(&still)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, fmt.Errorf("dispatch: checking a nudge is still true: %w", err)
	}
	if !still {
		return false, nil
	}
	n, err := match.DriveDemand(ctx, r.pool, occurrenceID, now)
	if err != nil {
		return false, err
	}
	return n > 0, nil
}

func (r *Router) tokensFor(ctx context.Context, userID uuid.UUID) ([]string, error) {
	rows, err := r.pool.Query(ctx,
		`SELECT token FROM push_tokens WHERE user_id = $1 AND disabled_at IS NULL`, userID)
	if err != nil {
		return nil, fmt.Errorf("outbox: loading push tokens: %w", err)
	}
	defer rows.Close()

	var out []string
	for rows.Next() {
		var t string
		if err := rows.Scan(&t); err != nil {
			return nil, fmt.Errorf("outbox: scanning push token: %w", err)
		}
		out = append(out, t)
	}
	return out, rows.Err()
}

func (r *Router) handleAskNext(ctx context.Context, m outbox.Message) error {
	var p struct {
		RequestID uuid.UUID `json:"request_id"`
	}
	if err := json.Unmarshal(m.Payload, &p); err != nil {
		return fmt.Errorf("%w: undecodable ask_next payload: %v", outbox.ErrPermanent, err)
	}
	if p.RequestID == uuid.Nil {
		return fmt.Errorf("%w: ask_next payload names no request", outbox.ErrPermanent)
	}
	return r.askNext(ctx, p.RequestID)
}

// WakeShortlist bounds how many waiting requests one trip wakes at a time.
//
// The rest are not lost: they keep their place in the queue, which is ordered
// by how long each has waited, and the next thing that happens to this trip
// wakes them. A driver declining or letting an offer lapse is such a thing, so
// the queue drains on its own as the conversation moves.
const WakeShortlist = 10

// handleWake asks a trip who has been waiting for it, and puts each of them
// back through the ordinary ask machinery.
//
// A trip that has been cancelled, filled or deleted since the wake was queued
// simply wakes nobody: the query returns no rows and the message is done. That
// is the right answer rather than a failure, because retrying cannot bring a
// cancelled trip back and dead-lettering it would say something went wrong when
// nothing did.
func (r *Router) handleWake(ctx context.Context, m outbox.Message) error {
	var p struct {
		OccurrenceID uuid.UUID `json:"occurrence_id"`
	}
	if err := json.Unmarshal(m.Payload, &p); err != nil {
		return fmt.Errorf("%w: undecodable wake_waiting payload: %v", outbox.ErrPermanent, err)
	}
	if p.OccurrenceID == uuid.Nil {
		return fmt.Errorf("%w: wake_waiting payload names no occurrence", outbox.ErrPermanent)
	}

	// Whoever's radar was looking for this is told as well.
	if err := radar.Notify(ctx, r.pool, p.OccurrenceID, r.clock.Now()); err != nil {
		return err
	}

	waiting, err := match.Waiting(ctx, r.pool, match.WaitingQuery{
		OccurrenceID: p.OccurrenceID,
		Now:          r.clock.Now(),
		Limit:        WakeShortlist,
	})
	if err != nil {
		return err
	}
	if len(waiting) == WakeShortlist {
		// Said out loud rather than left to be inferred. A cap that silently
		// truncates reads afterwards as "everyone was reached".
		slog.Info("waking a shortlist of the requests waiting for a trip",
			"occurrence", p.OccurrenceID, "woken", len(waiting),
			"note", "more may be waiting; they keep their place and the next change to this trip wakes them")
	}

	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("dispatch: begin wake: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	for _, requestID := range waiting {
		payload, err := json.Marshal(map[string]any{"request_id": requestID})
		if err != nil {
			return fmt.Errorf("dispatch: encoding ask_next for %s: %w", requestID, err)
		}
		// Keyed off this wake rather than the clock. The handler is retried
		// whole, so a crash after the seventh of ten children has to produce
		// the same ten keys on the way back through, or the first six arrive
		// twice and the same driver is asked twice about the same trip.
		if err := outbox.Enqueue(ctx, tx, outbox.Message{
			Kind:           "ask_next",
			IdempotencyKey: "ask_next:wake:" + m.IdempotencyKey + ":" + requestID.String(),
			Payload:        payload,
		}, r.clock.Now()); err != nil {
			return err
		}
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("dispatch: commit wake: %w", err)
	}
	return nil
}

// handleReopen puts a passenger whose seat was cancelled back in the matching
// queue, and asks the next driver for them.
//
// This is deliberately not done by the transaction that cancelled the seat.
// Suspending an account, closing one, and a driver calling off a departure are
// each one transaction by design — a half-applied suspension is the bug the
// whole cascade exists to prevent — and each of them holds the driver's user
// row, the occurrence and the bookings. Reopening the passengers' requests
// inside that transaction adds a lock on rows belonging to an unbounded set of
// other people, taken after the occurrence and without their user rows, which is
// the one order the rest of the app does not use. Two moderators acting at once
// could then each hold what the other was waiting for.
//
// So the cancelling transaction records what happened and commits, and the
// recovery happens here, where the rows can be taken in the ordinary order:
// the passenger, then their request.
//
// Everything the producer knew is re-read rather than trusted. Between the
// cancellation committing and this running, the passenger may have cancelled
// the request themselves, been suspended, closed their account, been matched to
// somebody else, or run out of window. Each of those makes this message a
// no-op, which is a success and not a failure: there is nothing to retry and
// nothing went wrong.
func (r *Router) handleReopen(ctx context.Context, m outbox.Message) error {
	var p struct {
		BookingID uuid.UUID `json:"booking_id"`
		RequestID uuid.UUID `json:"request_id"`
		Reason    string    `json:"reason"`
	}
	if err := json.Unmarshal(m.Payload, &p); err != nil {
		return fmt.Errorf("%w: undecodable reopen_request payload: %v", outbox.ErrPermanent, err)
	}
	if p.BookingID == uuid.Nil || p.RequestID == uuid.Nil {
		return fmt.Errorf("%w: reopen_request payload names no booking and request", outbox.ErrPermanent)
	}

	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("dispatch: begin reopen: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	// The booking has to be the one this request most recently had.
	//
	// Being vacant is not the same as having been vacated by this booking, and
	// the difference is reachable: a passenger stranded, rematched and stranded
	// again has two recoveries owed, and the outbox is at-least-once. A replay
	// of the first, arriving after the second driver cancelled, finds exactly
	// what it expects — matched, no live booking — and consumes the reopening
	// the second one was going to do, while carrying the first cancellation's
	// key, which the outbox has already seen and drops. The request is left open
	// with nobody being asked.
	//
	// A request holds at most one confirmed or completed booking at a time, so
	// the newest booking it has is the one that last owned the match, and that
	// is what makes the ordering here an answer about causation rather than
	// about vacancy. The request id is checked against the booking too, rather
	// than trusted alongside it: the payload names both, and nothing else makes
	// them agree.
	var passengerID uuid.UUID
	err = tx.QueryRow(ctx, `
		SELECT b.passenger_id FROM bookings b
		 WHERE b.id = $1 AND b.request_id = $2
		   AND NOT EXISTS (
		         SELECT 1 FROM bookings later
		          WHERE later.request_id = b.request_id
		            AND (later.created_at, later.id) > (b.created_at, b.id))`,
		p.BookingID, p.RequestID).Scan(&passengerID)
	if errors.Is(err, pgx.ErrNoRows) {
		// The booking is gone, does not belong to that request, or has been
		// superseded by a later match. Nothing to recover, and nothing that
		// retrying fixes.
		return nil
	}
	if err != nil {
		return fmt.Errorf("dispatch: loading the cancelled booking: %w", err)
	}

	// The passenger first, and shared rather than exclusive, which is the order
	// and the strength every other path between two people uses. Suspension and
	// closure take this row exclusively, so either they wait and then see the
	// reopened request, or this waits and then reads the status they wrote.
	var accountStatus string
	if err := tx.QueryRow(ctx,
		`SELECT status FROM users WHERE id = $1 FOR SHARE`, passengerID).Scan(&accountStatus); err != nil {
		return fmt.Errorf("dispatch: locking the passenger: %w", err)
	}
	if accountStatus != "active" {
		return nil
	}

	// One statement decides. A request is reopened only if it is still the one
	// this booking was for: still matched, still inside its window, and with no
	// live booking of its own — which, given that a request may hold at most one
	// confirmed or completed booking at a time, is what "this cancellation is
	// still the most recent thing that happened to it" means.
	tag, err := tx.Exec(ctx, `
		UPDATE ride_requests rr SET status = 'open', updated_at = now()
		 WHERE rr.id = $1
		   AND rr.status = 'matched'
		   AND rr.window_end > $2
		   AND NOT EXISTS (
		         SELECT 1 FROM bookings b
		          WHERE b.request_id = rr.id AND b.status IN ('confirmed','completed'))`,
		p.RequestID, r.clock.Now())
	if err != nil {
		return fmt.Errorf("dispatch: reopening the request: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return nil
	}

	payload, err := json.Marshal(map[string]any{"request_id": p.RequestID, "reason": p.Reason})
	if err != nil {
		return fmt.Errorf("dispatch: encoding ask_next for %s: %w", p.RequestID, err)
	}
	// Keyed on the seat that was lost, so the same cancellation asks once
	// however many times this message is redelivered, while somebody stranded a
	// second time — rematched, and stranded again by the next driver — is a
	// different booking and so a different key.
	if err := outbox.Enqueue(ctx, tx, outbox.Message{
		Kind:           "ask_next",
		IdempotencyKey: "ask_next:reopen:" + p.BookingID.String(),
		Payload:        payload,
	}, r.clock.Now()); err != nil {
		return err
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("dispatch: commit reopen: %w", err)
	}
	return nil
}

// answering is how long a rule's answer may take before a marker with the ask
// still pending is taken for the leftover of a crash.
const answering = time.Minute

// answeredByRule says whether the ask's push is to be dropped. The marker is
// written before the answer, so a pending ask may yet be refused to the rule and
// need its question: an error keeps the message for a retry.
func (r *Router) answeredByRule(ctx context.Context, askID uuid.UUID) (bool, error) {
	var status string
	var at time.Time
	err := r.pool.QueryRow(ctx, `SELECT a.status, m.answered_at FROM ask_rule_answers m
		JOIN asks a ON a.id = m.ask_id WHERE m.ask_id = $1`, askID).Scan(&status, &at)
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return false, nil
	case err != nil:
		return false, fmt.Errorf("dispatch: checking the rules: %w", err)
	case status != "pending":
		return true, nil
	case r.clock.Now().Sub(at) < answering:
		return false, fmt.Errorf("dispatch: ask %s is being answered by a rule", askID)
	}
	return false, nil
}
