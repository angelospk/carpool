package store_test

import (
	"context"
	"os"
	"testing"

	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"

	"carpool/internal/store"
	"carpool/internal/store/testdb"
)

// Rolling the sign-in migrations back and forward again keeps every account,
// and an identity account comes back without a login phone.
func TestSignInMigrationsDownKeepsUsers(t *testing.T) {
	ctx := context.Background()
	pool := testdb.Fresh(t)
	if err := store.Migrate(ctx, pool); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `WITH r AS (
			INSERT INTO regions (name, boundary)
			VALUES ('r', ST_Multi(ST_GeomFromText('POLYGON((25 40, 26 40, 26 41, 25 41, 25 40))', 4326))) RETURNING id)
		INSERT INTO users (phone, name, date_of_birth, home_region_id)
		SELECT v.phone, v.name, '1990-01-01', r.id FROM r,
			(VALUES (NULL, 'a'), (NULL, 'b'), ('+306900000001', 'c')) v(phone, name)`); err != nil {
		t.Fatal(err)
	}
	db := stdlib.OpenDBFromPool(pool)
	defer func() { _ = db.Close() }()
	goose.SetBaseFS(os.DirFS("."))
	goose.SetLogger(goose.NopLogger())
	count := func(where string) (n int) {
		if err := pool.QueryRow(ctx, `SELECT count(*) FROM users WHERE `+where).Scan(&n); err != nil {
			t.Fatal(err)
		}
		return n
	}
	for range 2 {
		if err := goose.DownToContext(ctx, db, "migrations", 64); err != nil {
			t.Fatalf("down: %v", err)
		}
		if count("true") != 3 {
			t.Fatalf("down left %d users", count("true"))
		}
		if err := store.Migrate(ctx, pool); err != nil {
			t.Fatalf("up again: %v", err)
		}
		if count("true") != 3 || count("phone IS NULL") != 2 {
			t.Fatalf("up again: %d users, %d without phone", count("true"), count("phone IS NULL"))
		}
	}
}
