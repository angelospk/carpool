-- +goose Up
-- «Ναι, αλλά στο βενζινάδικο»: a driver answers an ask with another place to
-- meet. One per ask; a new one replaces it. The seat closes only when the
-- passenger agrees.
CREATE TABLE ask_proposals (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    ask_id     uuid NOT NULL UNIQUE REFERENCES asks (id) ON DELETE CASCADE,
    point      geometry(Point, 4326) NOT NULL,
    label      text NOT NULL CHECK (char_length(label) BETWEEN 1 AND 120),
    created_at timestamptz NOT NULL
);

-- +goose Down
DROP TABLE ask_proposals;
