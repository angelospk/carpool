-- +goose Up

-- A reported request is evidence: the janitor leaves it alone.
CREATE TABLE guest_reports (
    request_id uuid PRIMARY KEY REFERENCES guest_requests(id) ON DELETE CASCADE,
    reason     text NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 500),
    created_at timestamptz NOT NULL
);

-- +goose Down
DROP TABLE guest_reports;
