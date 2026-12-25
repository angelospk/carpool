-- +goose Up
-- Contact numbers are exposed only in an existing confirmed booking. No
-- separate agreement table is needed.
-- +goose Down
SELECT 1;
