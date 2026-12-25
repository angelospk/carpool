-- +goose Up
-- What somebody listens to; co-riders only ever see what they share.
-- channels_off names the ways of contact somebody turned off; contact_hidden
-- turns them all off.
ALTER TABLE users
    ADD COLUMN music          text[] NOT NULL DEFAULT '{}',
    ADD COLUMN channels_off   text[] NOT NULL DEFAULT '{}',
    ADD COLUMN contact_hidden boolean NOT NULL DEFAULT false;

-- Who should know where its owner is. The message is sent by their phone,
-- never by the server.
CREATE TABLE safety_contacts (
    user_id   uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    name      text NOT NULL,
    phone     text NOT NULL,
    on_start  boolean NOT NULL DEFAULT true,
    on_arrive boolean NOT NULL DEFAULT true,
    on_late   boolean NOT NULL DEFAULT false
);

-- +goose Down
DROP TABLE safety_contacts;
ALTER TABLE users DROP COLUMN music, DROP COLUMN channels_off, DROP COLUMN contact_hidden;
