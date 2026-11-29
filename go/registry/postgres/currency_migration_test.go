package postgres_test

import (
	"context"
	"errors"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/jmoiron/sqlx"
	"github.com/shopspring/decimal"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
)

// TestCurrencyMigrationRegistry_Postgres_HappyPath exercises the
// pending → running → completed transitions and verifies that the
// daily-cap query, in-flight query, and audit-row write all return
// the expected results against a real Postgres backend.
func TestCurrencyMigrationRegistry_Postgres_HappyPath(t *testing.T) {
	dsn := skipIfNoPostgreSQL(t)
	c := qt.New(t)

	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	ctx := context.Background()
	user := getTestUser(c, registrySet)
	groupID := getTestGroupID(c, registrySet, user)

	pool, err := getOrCreatePool(dsn)
	c.Assert(err, qt.IsNil)
	dbx := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")

	// Build a separate factory so we can grab a service registry that
	// the worker uses (TX1/TX2 simulation).
	factory := postgres.NewCurrencyMigrationRegistry(dbx)
	serviceReg := factory.CreateServiceRegistry()

	created, err := registrySet.CurrencyMigrationRegistry.Create(ctx, models.CurrencyMigration{
		FromCurrency: "USD",
		ToCurrency:   "EUR",
		ExchangeRate: decimal.NewFromFloat(0.92),
	})
	c.Assert(err, qt.IsNil)
	c.Assert(created.Status, qt.Equals, models.CurrencyMigrationStatusPending)

	// In-flight query sees the pending row.
	inFlight, err := registrySet.CurrencyMigrationRegistry.InFlightForGroup(ctx, groupID)
	c.Assert(err, qt.IsNil)
	c.Assert(inFlight, qt.IsNotNil)
	c.Assert(inFlight.ID, qt.Equals, created.ID)

	// Worker flips to running, then to completed.
	now := time.Now().UTC()
	c.Assert(serviceReg.UpdateStatus(ctx, created.ID, registry.CurrencyMigrationStatusPatch{
		Status:    models.CurrencyMigrationStatusRunning,
		StartedAt: &now,
	}), qt.IsNil)
	cnt := 1
	completed := now.Add(time.Second)
	c.Assert(serviceReg.UpdateStatus(ctx, created.ID, registry.CurrencyMigrationStatusPatch{
		Status:         models.CurrencyMigrationStatusCompleted,
		CompletedAt:    &completed,
		CommodityCount: &cnt,
	}), qt.IsNil)

	// Daily cap registers the new completed row.
	dailyCnt, err := registrySet.CurrencyMigrationRegistry.CompletedTodayForGroup(ctx, groupID, completed)
	c.Assert(err, qt.IsNil)
	c.Assert(dailyCnt, qt.Equals, 1)

	// Re-fetch and verify status fields.
	round, err := registrySet.CurrencyMigrationRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(round.Status, qt.Equals, models.CurrencyMigrationStatusCompleted)
	c.Assert(round.CompletedAt, qt.IsNotNil)
	c.Assert(round.CommodityCount, qt.Equals, 1)
}

// TestCurrencyMigrationRegistry_Postgres_ParallelInFlightUniqueViolation
// is the integration test mandated by issue #1550 §4: two parallel raw
// inserts with the same group_id and status='pending' must result in
// exactly one success and one ErrMigrationInFlight (mapped from
// Postgres SQLState 23505 on the partial unique index).
func TestCurrencyMigrationRegistry_Postgres_ParallelInFlightUniqueViolation(t *testing.T) {
	skipIfNoPostgreSQL(t)
	c := qt.New(t)

	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	ctx := context.Background()

	// Fire both Create calls concurrently. We don't strictly need
	// goroutines (the partial unique index serialises at INSERT time
	// anyway), but doing it concurrently catches accidental
	// application-level check-then-act regressions: a check-then-act
	// could pass both check phases and then both INSERT phases would
	// try to write a pending row.
	type result struct {
		op  *models.CurrencyMigration
		err error
	}
	results := make(chan result, 2)
	var wg sync.WaitGroup
	for range 2 {
		wg.Go(func() {
			op, err := registrySet.CurrencyMigrationRegistry.Create(ctx, models.CurrencyMigration{
				FromCurrency: "USD",
				ToCurrency:   "EUR",
				ExchangeRate: decimal.NewFromFloat(0.92),
			})
			results <- result{op: op, err: err}
		})
	}
	wg.Wait()
	close(results)

	var succeeded int
	var conflictErrors int
	for r := range results {
		switch {
		case r.err == nil:
			c.Assert(r.op, qt.IsNotNil)
			c.Assert(r.op.Status, qt.Equals, models.CurrencyMigrationStatusPending)
			succeeded++
		case errors.Is(r.err, registry.ErrMigrationInFlight):
			conflictErrors++
		default:
			c.Fatalf("unexpected error: %v", r.err)
		}
	}
	c.Assert(succeeded, qt.Equals, 1, qt.Commentf("exactly one INSERT must succeed"))
	c.Assert(conflictErrors, qt.Equals, 1, qt.Commentf("the loser must surface ErrMigrationInFlight"))
}

// TestCurrencyMigrationRegistry_Postgres_FailedRunsDontCount verifies
// that a failed run does not consume daily-cap quota — only completed
// rows count.
func TestCurrencyMigrationRegistry_Postgres_FailedRunsDontCount(t *testing.T) {
	dsn := skipIfNoPostgreSQL(t)
	c := qt.New(t)

	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	ctx := context.Background()
	user := getTestUser(c, registrySet)
	groupID := getTestGroupID(c, registrySet, user)

	pool, err := getOrCreatePool(dsn)
	c.Assert(err, qt.IsNil)
	dbx := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
	serviceReg := postgres.NewCurrencyMigrationRegistry(dbx).CreateServiceRegistry()

	// Migration #1 fails.
	created, err := registrySet.CurrencyMigrationRegistry.Create(ctx, models.CurrencyMigration{
		FromCurrency: "USD",
		ToCurrency:   "EUR",
		ExchangeRate: decimal.NewFromFloat(0.92),
	})
	c.Assert(err, qt.IsNil)
	now := time.Now().UTC()
	c.Assert(serviceReg.UpdateStatus(ctx, created.ID, registry.CurrencyMigrationStatusPatch{
		Status:    models.CurrencyMigrationStatusRunning,
		StartedAt: &now,
	}), qt.IsNil)
	em := "boom"
	completedFail := now.Add(time.Second)
	c.Assert(serviceReg.UpdateStatus(ctx, created.ID, registry.CurrencyMigrationStatusPatch{
		Status:       models.CurrencyMigrationStatusFailed,
		CompletedAt:  &completedFail,
		ErrorMessage: &em,
	}), qt.IsNil)

	// Daily cap remains 0 — failed runs do not count.
	dailyCnt, err := registrySet.CurrencyMigrationRegistry.CompletedTodayForGroup(ctx, groupID, completedFail)
	c.Assert(err, qt.IsNil)
	c.Assert(dailyCnt, qt.Equals, 0)
}

// TestCurrencyMigrationRegistry_Postgres_LatestForGroup reads a group's newest
// migration. An older row of the group and a newer row of another group are
// passed over, in service mode too, where only the group_id filter tells the
// groups apart. The row must equal the stored one field by field.
func TestCurrencyMigrationRegistry_Postgres_LatestForGroup(t *testing.T) {
	c := qt.New(t)
	setA, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	ctx := context.Background()
	user := getTestUser(c, setA)
	groupA := getTestGroupID(c, setA, user)
	setB, groupB := newSecondGroupSet(t, user)
	_, emptyGroup := newSecondGroupSet(t, user)

	create := func(set *registry.Set, seed models.CurrencyMigration) *models.CurrencyMigration {
		c.Helper()
		created, err := set.CurrencyMigrationRegistry.Create(ctx, seed)
		c.Assert(err, qt.IsNil)
		got, err := set.CurrencyMigrationRegistry.Get(ctx, created.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(got.Status, qt.Equals, seed.Status)
		c.Assert(got.FromCurrency, qt.Equals, seed.FromCurrency)
		c.Assert(got.ToCurrency, qt.Equals, seed.ToCurrency)
		c.Assert(got.ExchangeRate.String(), qt.Equals, seed.ExchangeRate.String())
		c.Assert(got.CommodityCount, qt.Equals, seed.CommodityCount)
		c.Assert(got.TotalBefore.String(), qt.Equals, seed.TotalBefore.String())
		c.Assert(got.TotalAfter.String(), qt.Equals, seed.TotalAfter.String())
		c.Assert(got.PreviewToken, qt.DeepEquals, seed.PreviewToken)
		c.Assert(got.PreviewExpiresAt, qt.DeepEquals, new(models.DBTime(*seed.PreviewExpiresAt)))
		c.Assert(got.CreatedAt, qt.DeepEquals, models.DBTime(seed.CreatedAt))
		c.Assert(got.StartedAt, qt.DeepEquals, new(models.DBTime(*seed.StartedAt)))
		c.Assert(got.CompletedAt, qt.DeepEquals, new(models.DBTime(*seed.CompletedAt)))
		c.Assert(got.ErrorMessage, qt.Equals, seed.ErrorMessage)
		c.Assert(got.DiscardedAt, qt.DeepEquals, new(models.DBTime(*seed.DiscardedAt)))
		return got
	}
	seed := func(status models.CurrencyMigrationStatus, from, to, rate string, createdAt time.Time, errorMessage string) models.CurrencyMigration {
		return models.CurrencyMigration{
			Status:           status,
			FromCurrency:     models.Currency(from),
			ToCurrency:       models.Currency(to),
			ExchangeRate:     decimal.RequireFromString(rate),
			CommodityCount:   createdAt.Day(),
			TotalBefore:      new(decimal.RequireFromString("1000.50")),
			TotalAfter:       new(decimal.RequireFromString("921.75")),
			PreviewToken:     new("preview-token-" + from + "-" + to),
			PreviewExpiresAt: new(createdAt.Add(15 * time.Minute)),
			CreatedAt:        createdAt,
			StartedAt:        new(createdAt.Add(time.Minute)),
			CompletedAt:      new(createdAt.Add(2 * time.Minute)),
			ErrorMessage:     errorMessage,
			DiscardedAt:      new(createdAt.Add(time.Hour)),
		}
	}

	create(setA, seed(models.CurrencyMigrationStatusCompleted, "USD", "EUR", "0.9213", time.Date(2026, 1, 5, 10, 0, 0, 111111111, time.UTC), ""))
	latestA := create(setA, seed(models.CurrencyMigrationStatusFailed, "EUR", "CZK", "25.1234", time.Date(2026, 1, 6, 11, 0, 0, 222222222, time.UTC), "rate feed timed out"))
	latestB := create(setB, seed(models.CurrencyMigrationStatusCompleted, "GBP", "JPY", "189.5", time.Date(2026, 1, 7, 12, 0, 0, 333333333, time.UTC), ""))

	service := testFactorySet(t).CurrencyMigrationRegistryFactory.CreateServiceRegistry()

	testCases := []struct {
		name    string
		reg     registry.CurrencyMigrationRegistry
		groupID string
		want    *models.CurrencyMigration
	}{
		{name: "user mode", reg: setA.CurrencyMigrationRegistry, groupID: groupA, want: latestA},
		{name: "service mode, group with an older row", reg: service, groupID: groupA, want: latestA},
		{name: "service mode, other group", reg: service, groupID: groupB, want: latestB},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			got, err := tc.reg.LatestForGroup(ctx, tc.groupID)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.DeepEquals, tc.want)
		})
	}

	t.Run("group without migrations", func(t *testing.T) {
		c := qt.New(t)
		got, err := service.LatestForGroup(ctx, emptyGroup)
		c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
		c.Assert(got, qt.IsNil)
	})
}

// getTestGroupID returns the seeded test group ID for the test user.
func getTestGroupID(c *qt.C, set *registry.Set, user *models.User) string {
	c.Helper()
	groups, err := set.LocationGroupRegistry.ListByTenant(context.Background(), user.TenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(groups, qt.Not(qt.HasLen), 0)
	return groups[0].ID
}
