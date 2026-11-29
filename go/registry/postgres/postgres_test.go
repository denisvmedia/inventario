package postgres_test

import (
	"context"
	"fmt"
	"net/url"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5"

	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
)

func TestNewPostgresRegistrySet_CleanupClosesEveryPool(t *testing.T) {
	c := qt.New(t)
	baseDSN := skipIfNoPostgreSQL(t)
	dsn, appName := dsnWithApplicationName(c, baseDSN)
	observer := connectObserver(c, baseDSN)

	newFactorySet, cleanup := postgres.NewPostgresRegistrySet()
	c.Cleanup(func() { _ = cleanup() })
	first, err := newFactorySet(registry.Config(dsn))
	c.Assert(err, qt.IsNil)
	second, err := newFactorySet(registry.Config(dsn))
	c.Assert(err, qt.IsNil)
	c.Assert(first.PingFn(c.Context()), qt.IsNil)
	c.Assert(second.PingFn(c.Context()), qt.IsNil)
	c.Assert(countBackends(c, observer, appName), qt.Not(qt.Equals), 0)

	c.Assert(cleanup(), qt.IsNil)

	c.Assert(first.PingFn(c.Context()), qt.ErrorMatches, "sql: database is closed")
	c.Assert(second.PingFn(c.Context()), qt.ErrorMatches, "sql: database is closed")
	c.Assert(waitForNoBackends(c, observer, appName), qt.Equals, 0)
}

func TestNewPostgresRegistrySet_CleanupClosesPoolsOpenedAfterAnEarlierCleanup(t *testing.T) {
	c := qt.New(t)
	dsn := skipIfNoPostgreSQL(t)

	newFactorySet, cleanup := postgres.NewPostgresRegistrySet()
	c.Cleanup(func() { _ = cleanup() })
	_, err := newFactorySet(registry.Config(dsn))
	c.Assert(err, qt.IsNil)
	c.Assert(cleanup(), qt.IsNil)

	later, err := newFactorySet(registry.Config(dsn))
	c.Assert(err, qt.IsNil)
	c.Assert(later.PingFn(c.Context()), qt.IsNil)

	c.Assert(cleanup(), qt.IsNil)

	c.Assert(later.PingFn(c.Context()), qt.ErrorMatches, "sql: database is closed")
	c.Assert(cleanup(), qt.IsNil)
}

// dsnWithApplicationName returns dsn with an application_name no other test
// uses, so pg_stat_activity tells this test's connections apart.
func dsnWithApplicationName(c *qt.C, dsn string) (dsnWithName, appName string) {
	c.Helper()
	u, err := url.Parse(dsn)
	c.Assert(err, qt.IsNil)
	appName = fmt.Sprintf("cleanup-test-%d", time.Now().UnixNano())
	query := u.Query()
	query.Set("application_name", appName)
	u.RawQuery = query.Encode()
	return u.String(), appName
}

// connectObserver opens a connection outside the pools under test, to read
// pg_stat_activity.
func connectObserver(c *qt.C, dsn string) *pgx.Conn {
	c.Helper()
	conn, err := pgx.Connect(c.Context(), dsn)
	c.Assert(err, qt.IsNil)
	c.Cleanup(func() { c.Check(conn.Close(context.Background()), qt.IsNil) })
	return conn
}

// countBackends counts the server backends of the connections named appName.
func countBackends(c *qt.C, conn *pgx.Conn, appName string) int {
	c.Helper()
	var n int
	err := conn.QueryRow(c.Context(),
		"SELECT count(*) FROM pg_stat_activity WHERE application_name = $1", appName).Scan(&n)
	c.Assert(err, qt.IsNil)
	return n
}

// waitForNoBackends returns the number of backends named appName once it
// drops to zero, or after ten seconds. A backend leaves pg_stat_activity a
// moment after its client disconnects.
func waitForNoBackends(c *qt.C, conn *pgx.Conn, appName string) int {
	c.Helper()
	deadline := time.Now().Add(10 * time.Second)
	n := countBackends(c, conn, appName)
	for n > 0 && time.Now().Before(deadline) {
		time.Sleep(50 * time.Millisecond)
		n = countBackends(c, conn, appName)
	}
	return n
}

// Sets opened while other goroutines call cleanup are closed by one call or
// another, and the final call closes whatever is left.
func TestNewPostgresRegistrySet_CleanupClosesPoolsOpenedConcurrently(t *testing.T) {
	c := qt.New(t)
	baseDSN := skipIfNoPostgreSQL(t)
	dsn, appName := dsnWithApplicationName(c, baseDSN)
	u, err := url.Parse(dsn)
	c.Assert(err, qt.IsNil)
	query := u.Query()
	query.Set("pool_max_conns", "1")
	u.RawQuery = query.Encode()
	dsn = u.String()
	observer := connectObserver(c, baseDSN)

	newFactorySet, cleanup := postgres.NewPostgresRegistrySet()
	c.Cleanup(func() { _ = cleanup() })

	const openers, cleaners = 16, 4
	sets := make([]*registry.FactorySet, openers)
	errs := make([]error, openers)
	var wg sync.WaitGroup
	for i := range openers {
		wg.Go(func() {
			sets[i], errs[i] = newFactorySet(registry.Config(dsn))
		})
	}
	for range cleaners {
		wg.Go(func() { _ = cleanup() })
	}
	wg.Wait()
	c.Assert(cleanup(), qt.IsNil)

	for i := range openers {
		c.Assert(errs[i], qt.IsNil)
		c.Assert(sets[i].PingFn(c.Context()), qt.ErrorMatches, "sql: database is closed")
	}
	c.Assert(waitForNoBackends(c, observer, appName), qt.Equals, 0)
}
