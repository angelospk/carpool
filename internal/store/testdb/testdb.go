// Package testdb provides the integration-test database harness.
//
// Tests run against a real PostgreSQL + PostGIS: the matching SQL depends on
// PostGIS semantics that no fake can reproduce. The DSN comes from the
// environment so the same suite runs unchanged against a compose database, a
// testcontainer, or a locally installed server.
package testdb

import (
	"context"
	"fmt"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/store"
)

// DSNEnv names the environment variable holding the test database DSN.
const DSNEnv = "CARPOOL_TEST_DSN"

var dbCounter atomic.Int64

// Fresh returns a pool connected to a database created for this test, with
// every migration already applied.
//
// Each test gets its own database rather than sharing one with truncation
// between tests: it makes concurrency tests honest and stops one test's schema
// state leaking into another. The database is dropped on cleanup. It is a copy
// of a template that is migrated once, because migrating each one took most of
// the suite's running time.
//
// The test is skipped when no DSN is configured, so unit-only runs stay fast.
func Fresh(t *testing.T) *pgxpool.Pool {
	t.Helper()
	return create(t, true)
}

// Empty is Fresh without any migration applied, for the tests of the
// migrations themselves.
func Empty(t *testing.T) *pgxpool.Pool {
	t.Helper()
	return create(t, false)
}

func create(t *testing.T, migrated bool) *pgxpool.Pool {
	t.Helper()

	dsn := os.Getenv(DSNEnv)
	if dsn == "" {
		t.Skipf("%s is not set; skipping integration test", DSNEnv)
	}

	ctx := context.Background()

	admin, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatalf("connecting to %s: %v", DSNEnv, err)
	}
	defer admin.Close()

	name := fmt.Sprintf("carpool_test_%d_%d", os.Getpid(), dbCounter.Add(1))
	ddl := `CREATE DATABASE ` + quoteIdent(name)
	if migrated {
		tmpl, err := template(ctx, admin, dsn)
		if err != nil {
			t.Fatalf("preparing the template database: %v", err)
		}
		ddl += ` TEMPLATE ` + quoteIdent(tmpl)
	}
	if _, err := admin.Exec(ctx, ddl); err != nil {
		t.Fatalf("creating test database %s: %v", name, err)
	}

	pool, err := pgxpool.New(ctx, replaceDatabase(dsn, name))
	if err != nil {
		t.Fatalf("connecting to test database %s: %v", name, err)
	}

	t.Cleanup(func() {
		pool.Close()

		cleanup, err := pgxpool.New(context.Background(), dsn)
		if err != nil {
			t.Logf("could not reconnect to drop %s: %v", name, err)
			return
		}
		defer cleanup.Close()

		if _, err := cleanup.Exec(context.Background(),
			`DROP DATABASE IF EXISTS `+quoteIdent(name)+` WITH (FORCE)`); err != nil {
			t.Logf("dropping test database %s: %v", name, err)
		}
	})

	return pool
}

// templateLockID serialises building the template: go test runs packages as
// separate processes, side by side.
const templateLockID int64 = 0x6361_7270_6f6f_6c02

var (
	templateMu   sync.Mutex
	templateName string
)

// template returns the name of the migrated template database, building it if
// no earlier test run left one. It is built under another name and renamed, so
// a run that dies half way leaves nothing that looks finished.
func template(ctx context.Context, admin *pgxpool.Pool, dsn string) (string, error) {
	templateMu.Lock()
	defer templateMu.Unlock()
	if templateName != "" {
		return templateName, nil
	}

	name := "carpool_tmpl_" + store.SchemaHash()
	building := name + "_building"

	lock, err := admin.Acquire(ctx)
	if err != nil {
		return "", err
	}
	defer lock.Release()
	if _, err := lock.Exec(ctx, `SELECT pg_advisory_lock($1)`, templateLockID); err != nil {
		return "", fmt.Errorf("locking: %w", err)
	}
	defer func() { _, _ = lock.Exec(ctx, `SELECT pg_advisory_unlock($1)`, templateLockID) }()

	var exists bool
	if err := lock.QueryRow(ctx,
		`SELECT EXISTS (SELECT 1 FROM pg_database WHERE datname = $1)`, name).Scan(&exists); err != nil {
		return "", err
	}
	if !exists {
		if _, err := lock.Exec(ctx, `DROP DATABASE IF EXISTS `+quoteIdent(building)+` WITH (FORCE)`); err != nil {
			return "", err
		}
		if _, err := lock.Exec(ctx, `CREATE DATABASE `+quoteIdent(building)); err != nil {
			return "", err
		}
		pool, err := pgxpool.New(ctx, replaceDatabase(dsn, building))
		if err != nil {
			return "", err
		}
		err = store.Migrate(ctx, pool)
		// A database with a connection open can be neither renamed nor copied.
		pool.Close()
		if err != nil {
			return "", err
		}
		// Close returns before the server has ended the sessions.
		if _, err := lock.Exec(ctx,
			`SELECT pg_terminate_backend(pid, 5000) FROM pg_stat_activity WHERE datname = $1`, building); err != nil {
			return "", err
		}
		if _, err := lock.Exec(ctx,
			`ALTER DATABASE `+quoteIdent(building)+` RENAME TO `+quoteIdent(name)); err != nil {
			return "", err
		}
	}
	templateName = name
	return name, nil
}

// replaceDatabase swaps the database name in a postgres URL.
func replaceDatabase(dsn, name string) string {
	slash := strings.LastIndex(dsn, "/")
	if slash < 0 {
		return dsn
	}
	tail := ""
	if q := strings.Index(dsn[slash:], "?"); q >= 0 {
		tail = dsn[slash+q:]
	}
	return dsn[:slash+1] + name + tail
}

// quoteIdent quotes an identifier for use in DDL. Names here are generated, not
// user input, but quoting keeps the DDL well-formed regardless.
func quoteIdent(s string) string {
	return `"` + strings.ReplaceAll(s, `"`, `""`) + `"`
}
