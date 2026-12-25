-- +goose Up
CREATE TABLE contact_agreements (
    owner_id uuid NOT NULL REFERENCES users(id),
    requester_id uuid NOT NULL REFERENCES users(id),
    status text NOT NULL CHECK (status IN ('pending', 'accepted', 'declined')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (owner_id, requester_id),
    CHECK (owner_id <> requester_id)
);
-- +goose Down
DROP TABLE contact_agreements;
