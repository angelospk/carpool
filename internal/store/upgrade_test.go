package store_test

import (
	"context"
	"database/sql"
	"os"
	"strconv"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"

	"carpool/internal/store"
	"carpool/internal/store/testdb"
)

// irreversible is the newest migration whose Down refuses on purpose (00004
// would delete bookings; 00003 would bring a bug back).
const irreversible = 4

// liveSchema is the migration the deployed database is at before this branch.
const liveSchema = 48

// rows is every row of every table, as JSON, restricted to the given columns.
type rows map[string]struct{ columns, data string }

// dump reads the tables named by want with the columns they had then; with no
// want it takes every table as it is now.
func dump(t *testing.T, pool *pgxpool.Pool, want rows) rows {
	t.Helper()
	ctx := context.Background()
	if want == nil {
		want = rows{}
		found, err := pool.Query(ctx, `
			SELECT c.table_name, string_agg(quote_ident(c.column_name), ',' ORDER BY c.ordinal_position)
			  FROM information_schema.columns c JOIN information_schema.tables t USING (table_schema, table_name)
			 WHERE c.table_schema = 'public' AND t.table_type = 'BASE TABLE'
			   AND c.table_name NOT IN ('goose_db_version', 'spatial_ref_sys')
			 GROUP BY c.table_name`)
		if err != nil {
			t.Fatal(err)
		}
		defer found.Close()
		for found.Next() {
			var table, columns string
			if err := found.Scan(&table, &columns); err != nil {
				t.Fatal(err)
			}
			want[table] = struct{ columns, data string }{columns: columns}
		}
		if err := found.Err(); err != nil {
			t.Fatal(err)
		}
	}
	out := rows{}
	for table, x := range want {
		if err := pool.QueryRow(ctx, `SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY to_jsonb(r)::text), '[]')::text
			FROM (SELECT `+x.columns+` FROM `+table+`) r`).Scan(&x.data); err != nil {
			t.Fatalf("reading %s: %v", table, err)
		}
		out[table] = x
	}
	return out
}

func sameRows(t *testing.T, when string, before, after rows) {
	t.Helper()
	for table, x := range before {
		if got := after[table].data; got != x.data {
			t.Errorf("%s changed %s:\nwas %s\nis  %s", table, when, x.data, got)
		}
	}
}

// atLiveSchema is a database of the deployed schema with synthetic data in it.
func atLiveSchema(t *testing.T) (*pgxpool.Pool, rows) {
	t.Helper()
	ctx := context.Background()
	pool := testdb.Empty(t)
	if err := store.MigrateTo(ctx, pool, liveSchema); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile("testdata/at_00048.sql")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, string(data)); err != nil {
		t.Fatalf("seeding: %v", err)
	}
	seeded := dump(t, pool, nil)
	var full int
	for _, x := range seeded {
		if x.data != "[]" {
			full++
		}
	}
	if full < 20 {
		t.Fatalf("only %d tables hold data", full)
	}
	return pool, seeded
}

func TestUpgradeFromTheLiveSchemaKeepsTheData(t *testing.T) {
	pool, before := atLiveSchema(t)
	if err := store.Migrate(context.Background(), pool); err != nil {
		t.Fatalf("upgrade: %v", err)
	}
	sameRows(t, "by the upgrade", before, dump(t, pool, before))
}

func migrations(t *testing.T, pool *pgxpool.Pool) *sql.DB {
	t.Helper()
	db := stdlib.OpenDBFromPool(pool)
	t.Cleanup(func() { _ = db.Close() })
	goose.SetBaseFS(os.DirFS("."))
	goose.SetLogger(goose.NopLogger())
	if err := goose.SetDialect("postgres"); err != nil {
		t.Fatal(err)
	}
	return db
}

// Each migration in turn, newest first, goes down, up again and down. Down to
// the live schema the synthetic data stays in the tables; below it they are
// emptied, because 00025 refuses on purpose to run over existing accounts.
func TestEveryDownRunsAndUpWorksAgain(t *testing.T) {
	ctx := context.Background()
	pool, seeded := atLiveSchema(t)
	if err := store.Migrate(ctx, pool); err != nil {
		t.Fatal(err)
	}
	db := migrations(t, pool)

	version := func() int64 {
		v, err := goose.GetDBVersionContext(ctx, db)
		if err != nil {
			t.Fatal(err)
		}
		return v
	}
	steps := 0
	for v := version(); v > irreversible; v = version() {
		for _, step := range []struct {
			name string
			run  func() error
		}{
			{"down", func() error { return goose.DownContext(ctx, db, "migrations") }},
			{"up again", func() error { return goose.UpToContext(ctx, db, "migrations", v) }},
			{"down again", func() error { return goose.DownContext(ctx, db, "migrations") }},
		} {
			if err := step.run(); err != nil {
				t.Fatalf("migration %05d %s: %v", v, step.name, err)
			}
		}
		steps++
		if version() == liveSchema {
			// Rolling the whole branch back leaves what was there.
			sameRows(t, "by rolling back to the live schema", seeded, dump(t, pool, seeded))
			var tables []string
			for table := range seeded {
				tables = append(tables, table)
			}
			if _, err := pool.Exec(ctx, `TRUNCATE `+strings.Join(tables, ", ")+` CASCADE`); err != nil {
				t.Fatal(err)
			}
		}
	}
	if want := len(store.MigrationVersions()) - irreversible; steps != want {
		t.Errorf("rolled back %d migrations, want %d", steps, want)
	}
	if err := goose.DownContext(ctx, db, "migrations"); err == nil || !strings.Contains(err.Error(), "irreversible") {
		t.Fatalf("migration %05d down: %v, want it to refuse", irreversible, err)
	}
	if err := store.Migrate(ctx, pool); err != nil {
		t.Fatalf("up from %05d: %v", irreversible, err)
	}
	latest, _, _ := strings.Cut(store.MigrationVersions()[len(store.MigrationVersions())-1], "_")
	if want, err := strconv.ParseInt(latest, 10, 64); err != nil || version() != want {
		t.Errorf("version %d after migrating again, want %s", version(), latest)
	}
}

// 00003 refuses too, so the two below it are only reachable on a database of
// their own.
func TestTheFirstDownsRunAndUpWorksAgain(t *testing.T) {
	ctx := context.Background()
	refusing := testdb.Empty(t)
	if err := store.MigrateTo(ctx, refusing, irreversible-1); err != nil {
		t.Fatal(err)
	}
	if err := goose.DownContext(ctx, migrations(t, refusing), "migrations"); err == nil ||
		!strings.Contains(err.Error(), "irreversible") {
		t.Fatalf("migration %05d down: %v, want it to refuse", irreversible-1, err)
	}

	pool := testdb.Empty(t)
	if err := store.MigrateTo(ctx, pool, irreversible-2); err != nil {
		t.Fatal(err)
	}
	db := migrations(t, pool)
	for v := int64(irreversible - 2); v > 0; v-- {
		for _, step := range []struct {
			name string
			run  func() error
		}{
			{"down", func() error { return goose.DownContext(ctx, db, "migrations") }},
			{"up again", func() error { return goose.UpToContext(ctx, db, "migrations", v) }},
			{"down again", func() error { return goose.DownContext(ctx, db, "migrations") }},
		} {
			if err := step.run(); err != nil {
				t.Fatalf("migration %05d %s: %v", v, step.name, err)
			}
		}
	}
}
