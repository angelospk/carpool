package jobs

// guestOver is a guest request whose day is past: made before today in Athens,
// finished, and not reported.
const guestOver = `t.created_at < ((($1::timestamptz AT TIME ZONE 'Europe/Athens')::date::timestamp) AT TIME ZONE 'Europe/Athens')
	AND t.expires_at <= $1
	AND NOT EXISTS (SELECT 1 FROM guest_reports r WHERE r.request_id = t.id)`

// guestScrub empties a taken seat of the person. The row itself stays, because
// the departure's free seats count it.
const guestScrub = `
	WITH doomed AS (
	    SELECT t.ctid FROM guest_requests t
	     WHERE t.status = 'accepted' AND t.phone IS NOT NULL AND ` + guestOver + `
	     ORDER BY t.ctid
	     FOR UPDATE SKIP LOCKED
	     LIMIT $2
	)
	UPDATE guest_requests t
	   SET phone = NULL, phone_hash = NULL, device_hash = NULL, ip = NULL, guest_name = NULL, destination = NULL
	  FROM doomed WHERE t.ctid = doomed.ctid`
