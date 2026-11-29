package postgres_test

import (
	"context"
	"errors"
	"fmt"
	"net/url"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
)

// A migration that adds or drops a column changes what `SELECT *` and
// `RETURNING *` return. During a rolling upgrade the pods of the previous
// release keep their database connections, and with them whatever those
// connections prepared before the migration (#3112). These tests run registry
// calls through the pool NewPostgresRegistrySet builds, change the table from
// another connection, and run the same calls again. The pool has one
// connection, so the second call runs where the first one ran.

// columnChangeProbe is the column the tests add to a table and drop again.
const columnChangeProbe = "column_change_probe"

// sqlStateCachedPlanChanged is what PostgreSQL answers when a prepared
// statement's result columns changed: "cached plan must not change result
// type".
const sqlStateCachedPlanChanged = "0A000"

type columnChangeFixture struct {
	ctx        context.Context
	factorySet *registry.FactorySet // on a pool of one connection
	set        *registry.Set        // the user and group registries of factorySet
	owner      *pgxpool.Pool        // the shared test pool, connected as the schema owner
}

// newColumnChangeFixture builds the registries with newFactorySet, which gets
// the DSN of the test database.
func newColumnChangeFixture(t *testing.T, newFactorySet func(c *qt.C, dsn string) *registry.FactorySet) columnChangeFixture {
	t.Helper()
	c := qt.New(t)

	shared, cleanup := setupTestRegistrySet(t)
	t.Cleanup(cleanup)
	dsn := skipIfNoPostgreSQL(t)
	owner, err := getOrCreatePool(dsn)
	c.Assert(err, qt.IsNil)

	user := getTestUser(c, shared)
	groups, err := shared.LocationGroupRegistry.List(c.Context())
	c.Assert(err, qt.IsNil)
	c.Assert(groups, qt.Not(qt.HasLen), 0)

	factorySet := newFactorySet(c, dsn)

	ctx := appctx.WithGroup(appctx.WithUser(c.Context(), user), groups[0])
	set, err := factorySet.CreateUserRegistrySet(ctx)
	c.Assert(err, qt.IsNil)

	return columnChangeFixture{ctx: ctx, factorySet: factorySet, set: set, owner: owner}
}

// productionFactorySet builds the registries the way the server does, through
// NewPostgresRegistrySet, on a pool of one connection.
func productionFactorySet(c *qt.C, dsn string) *registry.FactorySet {
	c.Helper()
	u, err := url.Parse(dsn)
	c.Assert(err, qt.IsNil)
	query := u.Query()
	query.Set("pool_max_conns", "1")
	u.RawQuery = query.Encode()

	newFactorySet, closeFactorySet := postgres.NewPostgresRegistrySet()
	factorySet, err := newFactorySet(registry.Config(u.String()))
	c.Assert(err, qt.IsNil)
	c.Cleanup(func() { c.Check(closeFactorySet(), qt.IsNil) })
	return factorySet
}

// cacheStatementFactorySet builds the registries on a pool of one connection
// in pgx's default mode, cache_statement, which keeps every statement
// prepared on the connection.
func cacheStatementFactorySet(c *qt.C, dsn string) *registry.FactorySet {
	c.Helper()
	config, err := postgres.ParsePoolConfig(dsn)
	c.Assert(err, qt.IsNil)
	config.ConnConfig.DefaultQueryExecMode = pgx.QueryExecModeCacheStatement
	config.MaxConns = 1

	pool, err := pgxpool.NewWithConfig(c.Context(), config)
	c.Assert(err, qt.IsNil)
	c.Cleanup(pool.Close)
	db := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
	c.Cleanup(func() { c.Check(db.Close(), qt.IsNil) })
	return postgres.NewFactorySet(db)
}

// addProbe adds columnChangeProbe to table on the schema owner's connection,
// as a migration of the next release would. The column is gone again after
// the test.
func (fx columnChangeFixture) addProbe(c *qt.C, table string) {
	c.Helper()
	c.Cleanup(func() {
		_, err := fx.owner.Exec(context.Background(),
			fmt.Sprintf("ALTER TABLE %s DROP COLUMN IF EXISTS %s", table, columnChangeProbe))
		c.Check(err, qt.IsNil)
	})
	_, err := fx.owner.Exec(fx.ctx,
		fmt.Sprintf("ALTER TABLE %s ADD COLUMN %s TEXT", table, columnChangeProbe))
	c.Assert(err, qt.IsNil)
}

// dropProbe drops columnChangeProbe from table on the schema owner's
// connection.
func (fx columnChangeFixture) dropProbe(c *qt.C, table string) {
	c.Helper()
	_, err := fx.owner.Exec(fx.ctx,
		fmt.Sprintf("ALTER TABLE %s DROP COLUMN %s", table, columnChangeProbe))
	c.Assert(err, qt.IsNil)
}

func (fx columnChangeFixture) createFile(c *qt.C, title string) *models.FileEntity {
	c.Helper()
	file, err := fx.set.FileRegistry.Create(fx.ctx, models.FileEntity{
		Title:    title,
		Type:     models.FileTypeDocument,
		Category: models.FileCategoryDocuments,
		File: &models.File{
			Path:         title,
			OriginalPath: "files/" + title + ".pdf",
			Ext:          ".pdf",
			MIMEType:     "application/pdf",
		},
	})
	c.Assert(err, qt.IsNil)
	return file
}

// useFiles uploads a file and reads files back the ways the API does. Each
// call runs in a transaction that sets the row-level security context.
func (fx columnChangeFixture) useFiles(c *qt.C, title string) {
	c.Helper()
	created := fx.createFile(c, title)

	got, err := fx.set.FileRegistry.Get(fx.ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.Title, qt.Equals, title)

	all, err := fx.set.FileRegistry.List(fx.ctx)
	c.Assert(err, qt.IsNil)

	page, total, err := fx.set.FileRegistry.ListPaginated(fx.ctx, 0, 100, nil, nil, nil, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(page, qt.HasLen, len(all))
	c.Assert(total, qt.Equals, len(all))
}

// useWorkerControl writes and reads worker_control rows. These statements run
// outside a transaction.
func (fx columnChangeFixture) useWorkerControl(c *qt.C, reason string) {
	c.Helper()
	paused, err := fx.factorySet.WorkerControlRegistry.Pause(fx.ctx, string(models.WorkerTypeExport), "", reason)
	c.Assert(err, qt.IsNil)
	c.Assert(paused.Paused, qt.IsTrue)

	controls, err := fx.factorySet.WorkerControlRegistry.List(fx.ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(controls, qt.HasLen, 1)
	c.Assert(controls[0].Reason, qt.DeepEquals, new(reason))
}

// sqlState returns the SQLSTATE of the PostgreSQL error in err's chain, or ""
// when there is none.
func sqlState(err error) string {
	pgErr, ok := errors.AsType[*pgconn.PgError](err)
	if !ok {
		return ""
	}
	return pgErr.Code
}

// File reads, lists and uploads are the requests that failed on the old pods
// when a migration dropped a column of files.
func TestFileRegistry_ColumnChange_StatementsPreparedBeforeKeepWorking(t *testing.T) {
	c := qt.New(t)
	fx := newColumnChangeFixture(t, productionFactorySet)
	fx.useFiles(c, "before")

	fx.addProbe(c, "files")
	fx.useFiles(c, "after-add")

	fx.dropProbe(c, "files")
	fx.useFiles(c, "after-drop")
}

func TestWorkerControlRegistry_ColumnChange_StatementsPreparedBeforeKeepWorking(t *testing.T) {
	c := qt.New(t)
	fx := newColumnChangeFixture(t, productionFactorySet)
	fx.useWorkerControl(c, "before")

	fx.addProbe(c, "worker_control")
	fx.useWorkerControl(c, "after add")

	fx.dropProbe(c, "worker_control")
	fx.useWorkerControl(c, "after drop")
}

// In pgx's default mode, cache_statement, a statement prepared before the
// change fails once on the connection, and pgx prepares it again for the next
// call. This is the failure the tests above guard against.
func TestFileRegistry_ColumnChange_CacheStatementModeFailsOnce(t *testing.T) {
	c := qt.New(t)
	fx := newColumnChangeFixture(t, cacheStatementFactorySet)
	file := fx.createFile(c, "before")
	_, err := fx.set.FileRegistry.Get(fx.ctx, file.ID)
	c.Assert(err, qt.IsNil)

	fx.addProbe(c, "files")
	_, err = fx.set.FileRegistry.Get(fx.ctx, file.ID)
	c.Assert(sqlState(err), qt.Equals, sqlStateCachedPlanChanged, qt.Commentf("error: %v", err))
	_, err = fx.set.FileRegistry.Get(fx.ctx, file.ID)
	c.Assert(err, qt.IsNil)

	fx.dropProbe(c, "files")
	_, err = fx.set.FileRegistry.Get(fx.ctx, file.ID)
	c.Assert(sqlState(err), qt.Equals, sqlStateCachedPlanChanged, qt.Commentf("error: %v", err))
	_, err = fx.set.FileRegistry.Get(fx.ctx, file.ID)
	c.Assert(err, qt.IsNil)
}
