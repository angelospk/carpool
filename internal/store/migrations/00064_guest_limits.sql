-- +goose Up
CREATE UNIQUE INDEX guest_one_open_phone ON guest_requests(phone_hash) WHERE status IN ('open','contacted');
CREATE UNIQUE INDEX guest_one_open_device ON guest_requests(device_hash) WHERE status IN ('open','contacted');
-- +goose StatementBegin
CREATE FUNCTION guest_phone_cleanup(p_now timestamptz)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE n integer;
BEGIN
  DELETE FROM guest_requests g
   WHERE g.created_at < (p_now AT TIME ZONE 'Europe/Athens')::date - interval '1 day'
     AND NOT EXISTS (SELECT 1 FROM guest_reports r WHERE r.request_id = g.id);
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;
-- +goose StatementEnd
-- +goose Down
DROP FUNCTION guest_phone_cleanup(timestamptz);
DROP INDEX guest_one_open_device;
DROP INDEX guest_one_open_phone;
