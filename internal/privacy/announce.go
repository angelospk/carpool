package privacy

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/notices"
	"carpool/internal/outbox"
)

// ErrNoRide is a route or search that is not the caller's, or is over.
var ErrNoRide = errors.New("privacy: no such ride")

// Ride says which of the two a person is telling their own about.
type Ride struct {
	ID uuid.UUID
	// Route is a driver's route; otherwise a passenger's request.
	Route bool
}

// Audience is who the caller can tell, and what they will read. The counts are
// memberships, which the caller can already see: how many would actually get
// the message would say something about the filters of the others.
type Audience struct {
	Message   string          `json:"message"`
	Favorites int             `json:"favorites"`
	Groups    []AudienceGroup `json:"groups"`
}

// AudienceGroup is one of the caller's groups and how many others are in it.
type AudienceGroup struct {
	ID      uuid.UUID `json:"id"`
	Name    string    `json:"name"`
	Members int       `json:"members"`
}

// Preview returns the message and the lists for a ride of the caller's.
func Preview(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, ride Ride, now time.Time, loc *time.Location) (Audience, error) {
	message, err := message(ctx, pool, userID, ride, now, loc)
	if err != nil {
		return Audience{}, err
	}
	out := Audience{Message: message, Groups: []AudienceGroup{}}
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM favorites f
		JOIN users u ON u.id = f.favorite_id AND u.status = 'active'
		WHERE f.user_id = $1`, userID).Scan(&out.Favorites); err != nil {
		return Audience{}, fmt.Errorf("privacy: counting favourites: %w", err)
	}
	rows, err := pool.Query(ctx, `
		SELECT g.id, g.name,
		       (SELECT count(*) FROM group_members x
		         WHERE x.group_id = g.id AND x.left_at IS NULL AND x.user_id <> $1)
		  FROM group_members m JOIN groups g ON g.id = m.group_id
		 WHERE m.user_id = $1 AND m.left_at IS NULL
		 ORDER BY m.joined_at, g.id`, userID)
	if err != nil {
		return Audience{}, fmt.Errorf("privacy: groups: %w", err)
	}
	if out.Groups, err = pgx.CollectRows(rows, pgx.RowToStructByPos[AudienceGroup]); err != nil {
		return Audience{}, fmt.Errorf("privacy: groups: %w", err)
	}
	return out, nil
}

// Announce sends the message to the favourites and the groups chosen, to
// whoever among them the ride's own settings allow, once each per ride.
func Announce(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, ride Ride, favorites bool,
	groupIDs []uuid.UUID, now time.Time, loc *time.Location,
) error {
	text, err := message(ctx, pool, userID, ride, now, loc)
	if err != nil {
		return err
	}
	// For a route the other person would be a passenger of the caller's car;
	// for a search, a driver the caller would travel with.
	from := `route_templates t
		 JOIN LATERAL (SELECT id FROM trip_occurrences
		                WHERE template_id = t.id AND status = 'scheduled' AND depart_earliest > $5
		                ORDER BY depart_earliest LIMIT 1) o ON true`
	where := `t.id = $2
		 AND (t.group_id IS NULL OR EXISTS (SELECT 1 FROM group_members gm
		       WHERE gm.group_id = t.group_id AND gm.user_id = who.id AND gm.left_at IS NULL))
		 AND ride_allowed($1, who.id, o.id, NULL)`
	if !ride.Route {
		from = `ride_requests r`
		where = `r.id = $2 AND $5::timestamptz IS NOT NULL
		 AND ride_allowed(who.id, $1, NULL, r.visibility)`
	}

	tx, err := pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("privacy: begin: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	rows, err := tx.Query(ctx, `
		WITH who AS (
			SELECT favorite_id AS id FROM favorites WHERE user_id = $1 AND $3
			UNION
			SELECT m.user_id FROM group_members mine
			  JOIN group_members m ON m.group_id = mine.group_id AND m.left_at IS NULL AND NOT m.muted
			 WHERE mine.user_id = $1 AND mine.left_at IS NULL AND mine.group_id = ANY($4)
		)
		INSERT INTO announcements (ride_id, user_id, created_at)
		SELECT $2, who.id, $5
		  FROM who
		  JOIN users u ON u.id = who.id AND u.status = 'active'
		  CROSS JOIN `+from+`
		 WHERE `+where+`
		   AND who.id <> $1
		   AND NOT EXISTS (SELECT 1 FROM blocks b
		                    WHERE (b.blocker_id = $1 AND b.blocked_id = who.id)
		                       OR (b.blocker_id = who.id AND b.blocked_id = $1))
		ON CONFLICT DO NOTHING
		RETURNING user_id`, userID, ride.ID, favorites, groupIDs, now)
	if err != nil {
		return fmt.Errorf("privacy: choosing who to tell: %w", err)
	}
	recipients, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return fmt.Errorf("privacy: choosing who to tell: %w", err)
	}
	for _, id := range recipients {
		notice, err := notices.Announce(id, ride.ID, text)
		if err != nil {
			return fmt.Errorf("privacy: building the notice: %w", err)
		}
		if err := outbox.Enqueue(ctx, tx, notice, now); err != nil {
			return err
		}
	}
	return tx.Commit(ctx)
}

var weekdays = [...]string{"την Κυριακή", "τη Δευτέρα", "την Τρίτη", "την Τετάρτη", "την Πέμπτη", "την Παρασκευή", "το Σάββατο"}

// when is "σήμερα στις 08:10", "αύριο στις 08:10" or the weekday.
func when(at, now time.Time, loc *time.Location) string {
	a, n := at.In(loc), now.In(loc)
	day := weekdays[a.Weekday()]
	switch a.Format("2006-01-02") {
	case n.Format("2006-01-02"):
		day = "σήμερα"
	case n.AddDate(0, 0, 1).Format("2006-01-02"):
		day = "αύριο"
	}
	return day + " στις " + a.Format("15:04")
}

// message is what the others will read. No article before the name: which one
// is right would say the sender's gender, which only the filters read.
func message(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, ride Ride, now time.Time, loc *time.Location) (string, error) {
	if loc == nil {
		loc = time.UTC
	}
	var name, to string
	var at time.Time
	var seats int
	query := `
		SELECT u.name, coalesce(r.destination_label, ''), r.window_start, r.seats
		  FROM ride_requests r JOIN users u ON u.id = r.passenger_id
		 WHERE r.id = $1 AND r.passenger_id = $2 AND r.status IN ('open', 'asking') AND r.window_end > $3`
	if ride.Route {
		query = `
		SELECT u.name, coalesce(t.destination_label, ''), o.depart_earliest, o.seats_free
		  FROM route_templates t
		  JOIN users u ON u.id = t.driver_id
		  JOIN trip_occurrences o ON o.template_id = t.id AND o.status = 'scheduled' AND o.depart_earliest > $3
		 WHERE t.id = $1 AND t.driver_id = $2 AND t.active
		 ORDER BY o.depart_earliest LIMIT 1`
	}
	err := pool.QueryRow(ctx, query, ride.ID, userID, now).Scan(&name, &to, &at, &seats)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", ErrNoRide
	}
	if err != nil {
		return "", fmt.Errorf("privacy: reading the ride: %w", err)
	}
	if fields := strings.Fields(name); len(fields) > 0 {
		name = fields[0]
	}
	if !ride.Route {
		return fmt.Sprintf("%s ψάχνει θέση για %s %s. Μήπως πας;", name, to, when(at, now, loc)), nil
	}
	room := fmt.Sprintf("έχει %d θέσεις. Θες μία;", seats)
	if seats == 1 {
		room = "έχει 1 θέση. Τη θες;"
	}
	return fmt.Sprintf("%s πάει %s %s και %s", name, to, when(at, now, loc), room), nil
}
