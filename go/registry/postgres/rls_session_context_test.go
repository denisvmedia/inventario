package postgres_test

import (
	"context"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/postgres"
	"go.5x5.cz/inventario/registry/postgres/store"
)

// Every user and group transaction starts by switching to inventario_app and
// setting the tenant and the user or the group that the RLS policies read, and
// a background-worker transaction in a group sets its tenant and group the same
// way (#3115). These tests pin what that setup leaves in the transaction, what it
// sends to PostgreSQL, and that the policies keep tenants and groups apart
// with it.

// statementRecorder is a pgx.QueryTracer that records each statement a pool
// sends and how many arguments it carried.
type statementRecorder struct {
	mu         sync.Mutex
	statements []recordedStatement
}

type recordedStatement struct {
	SQL  string
	Args int
}

func (r *statementRecorder) TraceQueryStart(ctx context.Context, _ *pgx.Conn, data pgx.TraceQueryStartData) context.Context {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.statements = append(r.statements, recordedStatement{SQL: data.SQL, Args: len(data.Args)})
	return ctx
}

func (*statementRecorder) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

// take returns the statements recorded so far and forgets them.
func (r *statementRecorder) take() []recordedStatement {
	r.mu.Lock()
	defer r.mu.Unlock()
	statements := r.statements
	r.statements = nil
	return statements
}

// newSessionContextDB returns a handle on a pool of one connection to dsn in
// the query exec mode the server uses, so consecutive transactions run on
// the same connection. tracer, when not nil, sees every statement.
func newSessionContextDB(c *qt.C, dsn string, tracer pgx.QueryTracer) *sqlx.DB {
	c.Helper()
	config, err := postgres.ParsePoolConfig(dsn)
	c.Assert(err, qt.IsNil)
	config.MaxConns = 1
	config.ConnConfig.Tracer = tracer
	guardPool(config)

	pool, err := pgxpool.NewWithConfig(c.Context(), config)
	c.Assert(err, qt.IsNil)
	c.Cleanup(pool.Close)
	db := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
	c.Cleanup(func() { c.Check(db.Close(), qt.IsNil) })
	return db
}

// sessionContext is what a transaction sees of its RLS session context. A
// setting the transaction did not set reads as empty.
type sessionContext struct {
	Role     string `db:"role"`
	TenantID string `db:"tenant_id"`
	UserID   string `db:"user_id"`
	GroupID  string `db:"group_id"`
}

func readSessionContext(ctx context.Context, tx *sqlx.Tx) (sessionContext, error) {
	var got sessionContext
	err := tx.GetContext(ctx, &got, `SELECT current_user::text AS role,
		COALESCE(current_setting('app.current_tenant_id', true), '') AS tenant_id,
		COALESCE(current_setting('app.current_user_id', true), '') AS user_id,
		COALESCE(current_setting('app.current_group_id', true), '') AS group_id`)
	return got, err
}

// userTx runs fn in the transaction of a user-scoped repository.
func userTx(ctx context.Context, db *sqlx.DB, tenantID, userID string, fn func(context.Context, *sqlx.Tx) error) error {
	return store.NewUserAwareSQLRegistry[models.Setting](db, userID, tenantID, "settings").Do(ctx, fn)
}

func TestRLSSessionContext_HoldsExactlyTheValuesOfItsTransaction(t *testing.T) {
	_, cleanup := setupTestRegistrySet(t) // creates the roles the setup switches to
	defer cleanup()
	c := qt.New(t)
	db := newSessionContextDB(c, skipIfNoPostgreSQL(t), nil)

	tests := []struct {
		name     string
		tenantID string
		id       string // the user's and the group's
	}{
		{name: "UUIDs", tenantID: uuid.NewString(), id: uuid.NewString()},
		{name: "quotes", tenantID: "o'neil", id: "it''s'"},
		{
			name:     "a quote that tries to end the literal",
			tenantID: "x'; SET LOCAL ROLE inventario_admin; SELECT '",
			id:       "y'; RESET ROLE; --",
		},
		{name: "semicolons, dollar quotes and comments", tenantID: "a;b", id: "$$;$$ /* -- */"},
		{name: "non-ASCII", tenantID: "tenant-ü", id: "группа-✓"},
	}

	// The user, the group and the background-worker transaction run one after
	// the other on the one connection of the pool, so each also shows that the
	// settings of the transaction before it are gone.
	for _, tt := range tests {
		c.Run(tt.name, func(c *qt.C) {
			var inUserTx, inGroupTx, inWorkerTx sessionContext
			err := userTx(c.Context(), db, tt.tenantID, tt.id, func(ctx context.Context, tx *sqlx.Tx) (err error) {
				inUserTx, err = readSessionContext(ctx, tx)
				return err
			})
			c.Assert(err, qt.IsNil)
			err = store.DoAsGroup(c.Context(), db, tt.tenantID, tt.id, func(ctx context.Context, tx *sqlx.Tx) (err error) {
				inGroupTx, err = readSessionContext(ctx, tx)
				return err
			})
			c.Assert(err, qt.IsNil)
			err = store.DoAsBackgroundWorkerInGroup(c.Context(), db, tt.tenantID, tt.id, func(ctx context.Context, tx *sqlx.Tx) (err error) {
				inWorkerTx, err = readSessionContext(ctx, tx)
				return err
			})
			c.Assert(err, qt.IsNil)

			c.Assert(inUserTx, qt.DeepEquals, sessionContext{Role: "inventario_app", TenantID: tt.tenantID, UserID: tt.id})
			c.Assert(inGroupTx, qt.DeepEquals, sessionContext{Role: "inventario_app", TenantID: tt.tenantID, GroupID: tt.id})
			c.Assert(inWorkerTx, qt.DeepEquals, sessionContext{Role: "inventario_background_worker", TenantID: tt.tenantID, GroupID: tt.id})
		})
	}
}

func TestRLSSessionContext_RefusesValuesThatCouldEndTheLiteral(t *testing.T) {
	_, cleanup := setupTestRegistrySet(t)
	defer cleanup()
	c := qt.New(t)
	recorder := &statementRecorder{}
	db := newSessionContextDB(c, skipIfNoPostgreSQL(t), recorder)

	valid := uuid.NewString()
	tests := []struct {
		name  string
		begin func(ctx context.Context) error
	}{
		{
			name: "backslash in the tenant of a user transaction",
			begin: func(ctx context.Context) error {
				return userTx(ctx, db, `t\'; RESET ROLE; --`, valid, noopTx)
			},
		},
		{
			name: "backslash in the user",
			begin: func(ctx context.Context) error {
				return userTx(ctx, db, valid, `u\`, noopTx)
			},
		},
		{
			name: "NUL byte in the user",
			begin: func(ctx context.Context) error {
				return userTx(ctx, db, valid, "u\x00", noopTx)
			},
		},
		{
			name: "backslash in the tenant of a group transaction",
			begin: func(ctx context.Context) error {
				return store.DoAsGroup(ctx, db, `t\`, valid, noopTx)
			},
		},
		{
			name: "NUL byte in the group",
			begin: func(ctx context.Context) error {
				return store.DoAsGroup(ctx, db, valid, "g\x00'; RESET ROLE; --", noopTx)
			},
		},
		{
			name: "backslash in the group of a background-worker transaction",
			begin: func(ctx context.Context) error {
				return store.DoAsBackgroundWorkerInGroup(ctx, db, valid, `g\'; RESET ROLE; --`, noopTx)
			},
		},
	}

	for _, tt := range tests {
		c.Run(tt.name, func(c *qt.C) {
			c.Assert(tt.begin(c.Context()), qt.ErrorIs, store.ErrInvalidSessionValue)
			c.Assert(recorder.take(), qt.HasLen, 0, qt.Commentf("nothing reaches PostgreSQL, not even BEGIN"))
		})
	}
}

// A statement without arguments goes through pgx's simple protocol in every
// query exec mode, so each recorded statement is one round trip, and the whole
// setup is one of them.
func TestRLSSessionContext_IsSetUpInOneStatement(t *testing.T) {
	_, cleanup := setupTestRegistrySet(t)
	defer cleanup()
	c := qt.New(t)
	recorder := &statementRecorder{}
	db := newSessionContextDB(c, skipIfNoPostgreSQL(t), recorder)

	tenantID, userID, groupID := uuid.NewString(), uuid.NewString(), uuid.NewString()

	tests := []struct {
		name string
		run  func(ctx context.Context) error
		want []recordedStatement
	}{
		{
			name: "user transaction",
			run: func(ctx context.Context) error {
				return userTx(ctx, db, tenantID, userID, noopTx)
			},
			want: []recordedStatement{
				{SQL: "begin"},
				{SQL: "SET LOCAL ROLE = inventario_app; " +
					"SET LOCAL app.current_tenant_id = '" + tenantID + "'; " +
					"SET LOCAL app.current_user_id = '" + userID + "'"},
				{SQL: "commit"},
			},
		},
		{
			name: "group transaction",
			run: func(ctx context.Context) error {
				return store.DoAsGroup(ctx, db, tenantID, groupID, noopTx)
			},
			want: []recordedStatement{
				{SQL: "begin"},
				{SQL: "SET LOCAL ROLE = inventario_app; " +
					"SET LOCAL app.current_tenant_id = '" + tenantID + "'; " +
					"SET LOCAL app.current_group_id = '" + groupID + "'"},
				{SQL: "commit"},
			},
		},
		{
			name: "background-worker transaction in a group",
			run: func(ctx context.Context) error {
				return store.DoAsBackgroundWorkerInGroup(ctx, db, tenantID, groupID, noopTx)
			},
			want: []recordedStatement{
				{SQL: "begin"},
				{SQL: "SET LOCAL ROLE = inventario_background_worker; " +
					"SET LOCAL app.current_tenant_id = '" + tenantID + "'; " +
					"SET LOCAL app.current_group_id = '" + groupID + "'"},
				{SQL: "commit"},
			},
		},
	}

	for _, tt := range tests {
		c.Run(tt.name, func(c *qt.C) {
			c.Assert(tt.run(c.Context()), qt.IsNil)
			c.Assert(recorder.take(), qt.DeepEquals, tt.want)
		})
	}
}

// TestRLSSessionContext_IsolatesTenantsAndGroups reads tables with no filter
// of its own, so the RLS policies are all that limits what each transaction
// sees. It connects as a login without BYPASSRLS that is merely a member of
// the application roles, like a real deployment.
func TestRLSSessionContext_IsolatesTenantsAndGroups(t *testing.T) {
	dsn := skipIfNoPostgreSQL(t)
	harnessSet, cleanup := setupTestRegistrySet(t)
	defer cleanup()
	c := qt.New(t)
	ctx := c.Context()

	pool, err := getOrCreatePool(dsn)
	c.Assert(err, qt.IsNil)
	harnessDB := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
	factorySet := postgres.NewFactorySet(harnessDB)
	service := factorySet.CreateServiceRegistrySet()

	userA := getTestUser(c, harnessSet)
	groups, err := service.LocationGroupRegistry.List(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(groups, qt.HasLen, 1)
	groupA1 := groups[0].ID

	tenantB, err := service.TenantRegistry.Create(ctx, models.Tenant{
		Name:   "Session Tenant B",
		Slug:   "session-tenant-b",
		Status: models.TenantStatusActive,
	})
	c.Assert(err, qt.IsNil)
	createUser := func(tenantID, email string) *models.User {
		user, err := service.UserRegistry.Create(ctx, models.User{
			TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenantID},
			Email:               email,
			Name:                email,
			IsActive:            true,
		})
		c.Assert(err, qt.IsNil)
		return user
	}
	userA2 := createUser(userA.TenantID, "second@test-org.com")
	userB := createUser(tenantB.ID, "owner@session-tenant-b.com")

	createGroup := func(user *models.User, name string) string {
		slug, err := models.GenerateGroupSlug()
		c.Assert(err, qt.IsNil)
		group, err := service.LocationGroupRegistry.Create(ctx, models.LocationGroup{
			TenantAwareEntityID: models.TenantAwareEntityID{TenantID: user.TenantID},
			Name:                name,
			Slug:                slug,
			Status:              models.LocationGroupStatusActive,
			CreatedBy:           user.ID,
			GroupCurrency:       models.Currency("USD"),
		})
		c.Assert(err, qt.IsNil)
		return group.ID
	}
	groupA2 := createGroup(userA, "Session Group A2")
	groupB1 := createGroup(userB, "Session Group B1")

	// The rows are written under the background-worker role, so the setup
	// under test decides only what is read.
	locations := store.NewGroupServiceSQLRegistry[models.Location](harnessDB, "locations")
	createLocation := func(user *models.User, groupID string) string {
		location, err := locations.Create(ctx, models.Location{
			TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{TenantID: user.TenantID, GroupID: groupID, CreatedByUserID: user.ID},
			Name:                     "Location of " + groupID,
			Address:                  "1 Test Street",
		}, nil)
		c.Assert(err, qt.IsNil)
		return location.ID
	}
	locationA1 := createLocation(userA, groupA1)
	locationA2 := createLocation(userA, groupA2)
	locationB1 := createLocation(userB, groupB1)

	slots := factorySet.OperationSlotRegistryFactory.CreateServiceRegistry()
	for _, user := range []*models.User{userA, userA2, userB} {
		_, err := slots.Create(ctx, models.OperationSlot{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: user.TenantID, UserID: user.ID},
			SlotID:                  1,
			OperationName:           "upload",
			CreatedAt:               time.Now().UTC(),
			ExpiresAt:               time.Now().UTC().Add(time.Hour),
		})
		c.Assert(err, qt.IsNil)
	}

	db := newSessionContextDB(c, nonBypassAppDSN(c, dsn), nil)

	locationsOf := func(ctx context.Context, tenantID, groupID string) ([]string, error) {
		ids := []string{}
		err := store.DoAsGroup(ctx, db, tenantID, groupID, func(ctx context.Context, tx *sqlx.Tx) error {
			return tx.SelectContext(ctx, &ids, "SELECT id FROM locations ORDER BY id")
		})
		return ids, err
	}
	slotUsersOf := func(ctx context.Context, tenantID, userID string) ([]string, error) {
		ids := []string{}
		err := userTx(ctx, db, tenantID, userID, func(ctx context.Context, tx *sqlx.Tx) error {
			return tx.SelectContext(ctx, &ids, "SELECT user_id FROM operation_slots ORDER BY user_id")
		})
		return ids, err
	}

	tests := []struct {
		name   string
		read   func(ctx context.Context, tenantID, id string) ([]string, error)
		tenant string
		id     string // the group's or the user's
		want   []string
	}{
		{name: "a group sees its own location", read: locationsOf, tenant: userA.TenantID, id: groupA1, want: []string{locationA1}},
		{name: "another group of the same tenant sees only its own", read: locationsOf, tenant: userA.TenantID, id: groupA2, want: []string{locationA2}},
		{name: "a group of another tenant sees only its own", read: locationsOf, tenant: tenantB.ID, id: groupB1, want: []string{locationB1}},
		{name: "a group under a tenant it is not in sees nothing", read: locationsOf, tenant: tenantB.ID, id: groupA1, want: []string{}},
		{name: "a user sees its own slot", read: slotUsersOf, tenant: userA.TenantID, id: userA.ID, want: []string{userA.ID}},
		{name: "another user of the same tenant sees only its own", read: slotUsersOf, tenant: userA.TenantID, id: userA2.ID, want: []string{userA2.ID}},
		{name: "a user of another tenant sees only its own", read: slotUsersOf, tenant: tenantB.ID, id: userB.ID, want: []string{userB.ID}},
		{name: "a user under a tenant it is not in sees nothing", read: slotUsersOf, tenant: tenantB.ID, id: userA.ID, want: []string{}},
	}

	for _, tt := range tests {
		c.Run(tt.name, func(c *qt.C) {
			got, err := tt.read(c.Context(), tt.tenant, tt.id)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.DeepEquals, tt.want)
		})
	}
}
