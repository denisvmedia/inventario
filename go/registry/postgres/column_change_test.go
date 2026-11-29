package postgres_test

import (
	"context"
	"fmt"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
)

// The registries' pool keeps every statement prepared on the connection that
// ran it (postgres.ParsePoolConfig), and PostgreSQL refuses to run a prepared
// statement whose result columns changed ("cached plan must not change result
// type", SQLSTATE 0A000). During a rolling upgrade the pods of the previous
// release keep their connections, and with them what those connections
// prepared before the migration (#3112). The registries name the columns they
// read (#3136), so a migration that adds a column, or drops one they do not
// name, changes none of their results. These tests run registry calls, change
// the table from another connection, and run the same calls again. The pool
// has one connection, so the second call runs where the first one ran and
// finds its statements prepared.

// columnChangeProbe is the column the tests add to a table and drop again.
const columnChangeProbe = "column_change_probe"

type columnChangeFixture struct {
	ctx        context.Context
	pool       *pgxpool.Pool        // the registries' pool, of one connection
	factorySet *registry.FactorySet // on pool
	set        *registry.Set        // the user and group registries of factorySet
	owner      *pgxpool.Pool        // the shared test pool, connected as the schema owner
}

// newColumnChangeFixture builds the registries on a pool that
// postgres.ParsePoolConfig configures, as the server does, with one
// connection.
func newColumnChangeFixture(t *testing.T) columnChangeFixture {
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

	config, err := postgres.ParsePoolConfig(dsn)
	c.Assert(err, qt.IsNil)
	guardPool(config)
	config.MaxConns = 1
	pool, err := pgxpool.NewWithConfig(c.Context(), config)
	c.Assert(err, qt.IsNil)
	t.Cleanup(pool.Close)
	db := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
	t.Cleanup(func() { c.Check(db.Close(), qt.IsNil) })
	factorySet := postgres.NewFactorySet(db)

	ctx := appctx.WithGroup(appctx.WithUser(c.Context(), user), groups[0])
	set, err := factorySet.CreateUserRegistrySet(ctx)
	c.Assert(err, qt.IsNil)

	return columnChangeFixture{ctx: ctx, pool: pool, factorySet: factorySet, set: set, owner: owner}
}

// assertStatementsPrepared checks that the registries' connection keeps
// prepared at least one statement that mentions table, so the calls after the
// column change run statements prepared before it.
func (fx columnChangeFixture) assertStatementsPrepared(c *qt.C, table string) {
	c.Helper()
	var prepared int
	err := fx.pool.QueryRow(fx.ctx,
		"SELECT count(*) FROM pg_prepared_statements WHERE strpos(statement, $1) > 0", table).Scan(&prepared)
	c.Assert(err, qt.IsNil)
	c.Assert(prepared, qt.Not(qt.Equals), 0, qt.Commentf("no statement on %s is prepared", table))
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

// File reads, lists and uploads are the requests that failed on the old pods
// when a migration dropped a column of files.
func TestFileRegistry_ColumnChange_StatementsPreparedBeforeKeepWorking(t *testing.T) {
	c := qt.New(t)
	fx := newColumnChangeFixture(t)
	fx.useFiles(c, "before")
	fx.assertStatementsPrepared(c, "files")

	fx.addProbe(c, "files")
	fx.useFiles(c, "after-add")

	fx.dropProbe(c, "files")
	fx.useFiles(c, "after-drop")
}

func TestWorkerControlRegistry_ColumnChange_StatementsPreparedBeforeKeepWorking(t *testing.T) {
	c := qt.New(t)
	fx := newColumnChangeFixture(t)
	fx.useWorkerControl(c, "before")
	fx.assertStatementsPrepared(c, "worker_control")

	fx.addProbe(c, "worker_control")
	fx.useWorkerControl(c, "after add")

	fx.dropProbe(c, "worker_control")
	fx.useWorkerControl(c, "after drop")
}
