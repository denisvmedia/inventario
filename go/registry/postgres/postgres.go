package postgres

import (
	"context"
	"errors"
	"slices"
	"sync"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/internal/metrics"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

const Name = "postgres"

func Register() (cleanup func() error) {
	newFn, cleanup := NewPostgresRegistrySet()
	registry.Register(Name, newFn)
	return cleanup
}

// NewFactorySet builds every PostgreSQL registry on dbx.
//
// During a rolling upgrade the pods of the previous version serve traffic
// against the schema the new version has migrated, whose tables may carry
// columns this binary does not know. The registries' queries name the columns
// they read (see store.Columns), so such a column reaches no scan. The handle
// is an unsafe one all the same: a plain sqlx handle refuses a row with a
// column the struct does not map ("missing destination name"), and the unsafe
// one skips it. Writes are not affected: every INSERT and UPDATE names its
// columns, so a column added with a default keeps that default or its current
// value.
//
// A field whose db tag names no column fails every statement that reads it;
// models.TestPtahFieldNameIsTheDBTag catches a tag that differs from its
// column before that.
func NewFactorySet(dbx *sqlx.DB) *registry.FactorySet {
	dbx = dbx.Unsafe()

	// Create factory instances that will create context-aware registries
	restoreStepFactory := NewRestoreStepRegistry(dbx)

	fs := &registry.FactorySet{}
	fs.LocationRegistryFactory = NewLocationRegistry(dbx)
	fs.AreaRegistryFactory = NewAreaRegistry(dbx)
	fs.SettingsRegistryFactory = NewSettingsRegistry(dbx)
	fs.FileRegistryFactory = NewFileRegistry(dbx)
	fs.CommodityRegistryFactory = NewCommodityRegistry(dbx)
	fs.CommodityEventRegistryFactory = NewCommodityEventRegistry(dbx)
	fs.TagRegistryFactory = NewTagRegistry(dbx)
	fs.CommodityLoanRegistryFactory = NewCommodityLoanRegistry(dbx)
	fs.CommodityServiceRegistryFactory = NewCommodityServiceRegistry(dbx)
	fs.SupplyLinkRegistryFactory = NewSupplyLinkRegistry(dbx)
	fs.SavedViewRegistryFactory = NewSavedViewRegistry(dbx)
	fs.MaintenanceScheduleRegistryFactory = NewMaintenanceScheduleRegistry(dbx)
	fs.CommodityReminderRegistryFactory = NewCommodityReminderRegistry(dbx)
	fs.CommodityDraftRegistryFactory = NewCommodityDraftRegistry(dbx)
	fs.IntakeRegistryFactory = NewIntakeRegistry(dbx)
	fs.IntakeDocumentRegistryFactory = NewIntakeDocumentRegistry(dbx)
	fs.DocumentReferenceRegistryFactory = NewDocumentReferenceRegistry(dbx)
	fs.SellerRegistryFactory = NewSellerRegistry(dbx)
	fs.ItemTypeRegistryFactory = NewItemTypeRegistry(dbx)
	fs.CustomFieldRegistryFactory = NewCustomFieldRegistry(dbx)
	fs.ExportRegistryFactory = NewExportRegistry(dbx)
	fs.RestoreStepRegistryFactory = restoreStepFactory
	fs.RestoreOperationRegistryFactory = NewRestoreOperationRegistry(dbx, restoreStepFactory)
	fs.TenantRegistry = NewTenantRegistry(dbx)
	fs.UserRegistry = NewUserRegistry(dbx)
	fs.RefreshTokenRegistry = NewRefreshTokenRegistry(dbx)
	fs.APITokenRegistry = NewAPITokenRegistry(dbx)
	fs.PersonalDataExportRegistry = NewPersonalDataExportRegistry(dbx)
	fs.LoginEventRegistry = NewLoginEventRegistry(dbx)
	fs.UserMFASecretRegistry = NewUserMFASecretRegistry(dbx)
	fs.AuditLogRegistry = NewAuditLogRegistry(dbx)
	fs.SystemAdminGrantRegistry = NewSystemAdminGrantRegistry(dbx)
	// Background-worker soft-pause control (issue #1308). Global control
	// plane — not tenant-scoped, no RLS (same posture as system_admin_grants).
	fs.WorkerControlRegistry = NewWorkerControlRegistry(dbx)
	fs.EmailVerificationRegistry = NewEmailVerificationRegistry(dbx)
	fs.PasswordResetRegistry = NewPasswordResetRegistry(dbx)
	// Magic-link sign-in tokens — service-mode lookup resolved before any
	// user session exists (same posture as reset/verification tokens).
	fs.MagicLinkTokenRegistry = NewMagicLinkTokenRegistry(dbx)
	// OAuth identities (#1394) — service-mode lookup keyed by
	// (provider, provider_user_id) during the callback before any user
	// session exists.
	fs.OAuthIdentityRegistry = NewOAuthIdentityRegistry(dbx)
	fs.ThumbnailGenerationJobRegistryFactory = NewThumbnailGenerationJobRegistry(dbx)
	fs.UserConcurrencySlotRegistryFactory = NewUserConcurrencySlotRegistry(dbx)
	fs.OperationSlotRegistryFactory = NewOperationSlotRegistryFactory(dbx)
	fs.LocationGroupRegistry = NewLocationGroupRegistry(dbx)
	fs.GroupMembershipRegistry = NewGroupMembershipRegistry(dbx)
	fs.GroupInviteRegistry = NewGroupInviteRegistry(dbx)
	fs.GroupInviteAuditRegistry = NewGroupInviteAuditRegistry(dbx)
	fs.GroupNotificationPrefRegistry = NewGroupNotificationPrefRegistry(dbx)
	fs.GroupPurger = NewGroupPurger(dbx)
	fs.TenantPurger = NewTenantPurger(dbx)
	fs.UserPurger = NewUserPurger(dbx)
	fs.UserContentOwnershipChecker = NewUserContentOwnershipChecker(dbx)
	fs.UserTenantMover = NewUserTenantMover(dbx)
	fs.CommodityGroupMover = NewCommodityGroupMover(dbx)
	fs.FailedJobRegistry = NewFailedJobRegistry(dbx)
	fs.WarrantyReminderRegistry = NewWarrantyReminderRegistry(dbx)
	fs.StorageQuotaReminderRegistry = NewStorageQuotaReminderRegistry(dbx)
	fs.WeeklyDigestSendRegistry = NewWeeklyDigestSendRegistry(dbx)
	fs.MaintenanceReminderRegistry = NewMaintenanceReminderRegistry(dbx)
	fs.CommodityReminderSendRegistry = NewCommodityReminderSendRegistry(dbx)
	fs.CurrencyMigrationRegistryFactory = NewCurrencyMigrationRegistry(dbx)
	fs.CommodityScanAuditRegistry = NewCommodityScanAuditRegistry(dbx)
	// Back-office identities (issue #1785) — platform-operator users
	// that live OUTSIDE the tenant model. Wired on FactorySet only;
	// not part of the per-request Set since back-office identities are
	// cross-cutting infra, not user-aware data.
	fs.BackofficeUserRegistry = NewBackofficeUserRegistry(dbx)
	// Back-office refresh tokens (issue #1785, Phase 2). No RLS on the
	// underlying table — the login flow runs before any DB session
	// context is set, so the registry uses a plain (non-RLS) repository
	// rather than the service-mode pattern the tenant-side
	// RefreshTokenRegistry uses to satisfy the RLS background-worker
	// policy.
	fs.BackofficeRefreshTokenRegistry = NewBackofficeRefreshTokenRegistry(dbx)
	// Back-office MFA secrets (issue #1785, Phase 4). One row per
	// back-office user; the operator CLI mints, regenerates, and wipes
	// rows. Same no-RLS rationale as the rest of the back-office tables.
	fs.BackofficeUserMFASecretRegistry = NewBackofficeUserMFASecretRegistry(dbx)
	// Installation-wide business-metrics source (#843). Runs its aggregate
	// reads under the background-worker role, so the counts and storage
	// totals span every tenant; the bootstrap layer adapts this into the
	// metrics.BusinessStats gauges. Service-mode only — never reachable
	// from a request path.
	fs.SystemStats = newSystemStatsFunc(dbx)
	fs.PingFn = dbx.PingContext

	return fs
}

// NewRegistrySetWithUserAndGroupID builds a per-request, user+group-aware
// registry set directly (no middleware). Group-scoped data registries (for
// the group-isolated tables) require a non-empty groupID: a missing group
// would let validation on TenantGroupAwareEntityID pass at the Go level but
// fail later with a NOT NULL / RLS violation that's hard to debug.
//
// The previous `NewRegistrySetWithUserID` helper took only (userID, tenantID)
// and implicitly passed groupID="". That shape was safe to call from user-
// scoped flows (refresh-token / settings bootstrap) but produced broken
// registry sets when called from group-scoped code paths. It was removed
// rather than fixed — callers that really don't need a group can pass "" to
// this function explicitly, which makes the intent visible at the call site.
func NewRegistrySetWithUserAndGroupID(dbx *sqlx.DB, userID, tenantID, groupID string) *registry.Set {
	ctx := appctx.WithUser(context.Background(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: userID},
			TenantID: tenantID,
		},
	})

	if groupID != "" {
		ctx = appctx.WithGroup(ctx, &models.LocationGroup{
			TenantAwareEntityID: models.TenantAwareEntityID{
				EntityID: models.EntityID{ID: groupID},
				TenantID: tenantID,
			},
		})
	}

	fs := NewFactorySet(dbx)
	s, err := fs.CreateUserRegistrySet(ctx)
	if err != nil {
		panic(err) // This maintains the same behavior as the original must.Must calls
	}
	return s
}

// NewPostgresRegistrySet returns a function that opens a connection pool for a
// DSN and builds the registries on it, and a cleanup function that closes
// every pool the first function opened.
//
// The registry-set function may be called more than once, and from several
// goroutines; each call opens a pool of its own. The cleanup closes them all,
// the newest first, and returns their errors joined. It blocks until every
// connection the pools handed out is released: pgxpool.Pool.Close waits for
// them, so a process that must exit within a deadline bounds the call.
// Calling cleanup again closes only the pools opened since the previous call,
// and a pool opened while a cleanup call is running is closed by the next one.
func NewPostgresRegistrySet() (registrySetFunc func(c registry.Config) (factorySet *registry.FactorySet, err error), cleanup func() error) {
	var (
		mu      sync.Mutex
		closers []func() error
	)

	cleanup = func() error {
		mu.Lock()
		pending := closers
		closers = nil
		mu.Unlock()

		errs := make([]error, 0, len(pending))
		for _, closePool := range slices.Backward(pending) {
			errs = append(errs, closePool())
		}
		return errors.Join(errs...)
	}

	registrySetFunc = func(c registry.Config) (factorySet *registry.FactorySet, err error) {
		parsed, err := c.Parse()
		if err != nil {
			return nil, errxtrace.Wrap("failed to parse config DSN", err)
		}

		if parsed.Scheme != Name {
			return nil, errxtrace.Wrap("invalid scheme", registry.ErrInvalidConfig, errx.Attrs("expected", Name, "got", parsed.Scheme))
		}

		// ParsePoolConfig sets the query exec mode the registries rely on;
		// leave it as it is.
		poolConfig, err := ParsePoolConfig(string(c))
		if err != nil {
			return nil, err
		}

		// DB query metrics (#843): attach the pgx QueryTracer so every
		// query is timed and counted by SQL verb. Set before the pool is
		// built so it applies to all connections in the pool.
		poolConfig.ConnConfig.Tracer = metrics.NewQueryTracer()

		// Set some reasonable defaults if not specified
		// Use smaller connection pools for testing to prevent exhaustion
		if poolConfig.MaxConns == 0 {
			poolConfig.MaxConns = 3
		}
		if poolConfig.MinConns == 0 {
			poolConfig.MinConns = 1
		}
		if poolConfig.MaxConnLifetime == 0 {
			poolConfig.MaxConnLifetime = 1 * time.Hour
		}
		if poolConfig.MaxConnIdleTime == 0 {
			poolConfig.MaxConnIdleTime = 30 * time.Minute
		}

		// Create the connection pool
		pool, err := pgxpool.NewWithConfig(context.Background(), poolConfig)
		if err != nil {
			return nil, errxtrace.Wrap("failed to create PostgreSQL connection pool", err)
		}

		// Test the connection
		if err := pool.Ping(context.Background()); err != nil {
			pool.Close()
			return nil, errxtrace.Wrap("failed to connect to PostgreSQL", err)
		}

		// Initialize the database schema
		if err := checkSchemaInited(pool); err != nil {
			pool.Close()
			return nil, errxtrace.Wrap("failed to initialize database schema", err)
		}

		// Pool-stats collector (#843): exposes pgxpool acquire/idle/total
		// gauges. *pgxpool.Pool satisfies metrics.PoolStatProvider via its
		// Stat() method. Unregistered on cleanup so per-test pools don't
		// leak collectors.
		unregisterPoolCollector := metrics.RegisterPoolCollector(pool)

		// Create sqlx DB wrapper from pgxpool
		sqlDB := stdlib.OpenDBFromPool(pool)
		sqlxDB := sqlx.NewDb(sqlDB, "pgx")

		// Create PostgreSQL factory set
		factorySet = NewFactorySet(sqlxDB)

		// The sql.DB keeps no idle connections (stdlib.OpenDBFromPool), so
		// closing it first only refuses new statements; pool.Close then waits
		// for the statements already running.
		mu.Lock()
		closers = append(closers, func() error {
			unregisterPoolCollector()
			err := sqlxDB.Close()
			pool.Close()
			return err
		})
		mu.Unlock()

		return factorySet, nil
	}

	return registrySetFunc, cleanup
}

// ParsePoolConfig parses dsn into the configuration of the registries'
// connection pool.
//
// The pool sends statements in pgx's cache-statement mode: a connection
// prepares each statement by name the first time it runs it and keeps it
// prepared, so every later run takes one round trip. PostgreSQL refuses to run
// a prepared statement whose result columns changed after it was prepared
// ("cached plan must not change result type", SQLSTATE 0A000), and inside a
// transaction, where almost every registry statement runs, that error aborts
// the whole transaction. The registries name every column they read
// (store.Columns, and select_list_guard_test.go keeps wildcard select lists
// out), so a migration that adds a column, or drops one that no statement
// names, changes no result. The pods of the previous release therefore keep
// working during a rolling upgrade. A column's type is part of the result,
// with its length, precision and collation: a migration that widens a
// VARCHAR(n) or a DECIMAL(p,s) still fails each statement that reads the
// column, once per connection, until pgx prepares it again.
//
// PostgreSQL may also run a prepared statement with a generic plan, one that
// does not depend on the arguments: after five runs when that plan costs no
// more, and at once for a statement without arguments. The RLS policies read
// the session context through STABLE functions, so a generic plan cannot fix
// a tenant or a group in place.
//
// A prepared statement exists only on the backend that prepared it, so a
// connection needs the same backend for its whole life: PostgreSQL itself, or
// a pooler in session mode. A pooler in transaction mode can run the next
// transaction on another backend, where the statement does not exist, unless
// it tracks prepared statements, as PgBouncer 1.21 and later do with
// max_prepared_statements above 0.
//
// pgx's other modes cost more or break writes. describe_exec describes every
// statement in a round trip of its own. cache_describe sends the statement
// text with every run, and the server parses and plans it each time. exec and
// simple_protocol send arguments as text typed from the Go value, and a
// driver.Valuer that returns JSON as []byte then reaches a jsonb column as
// bytea, which PostgreSQL rejects.
//
// The mode replaces any default_query_exec_mode in dsn. That pgx parameter is
// no setting operators can use: the same DSN reaches the migrator, whose
// lib/pq connection hands it to the server as a startup parameter, and pg_dump
// in the backup job, and the server and pg_dump both refuse it.
func ParsePoolConfig(dsn string) (*pgxpool.Config, error) {
	poolConfig, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		return nil, errxtrace.Wrap("failed to parse PostgreSQL connection string", err)
	}

	poolConfig.ConnConfig.DefaultQueryExecMode = pgx.QueryExecModeCacheStatement

	return poolConfig, nil
}

// checkSchemaInited checks if the database schema is up-to-date using Ptah
func checkSchemaInited(_ *pgxpool.Pool) error {
	// For now, skip schema validation in PostgreSQL registry
	// The schema validation should be handled by the application layer
	// This allows tests to work with the new Ptah migration system

	// TODO: Implement proper Ptah-based schema validation
	// For production use, consider adding a flag to enable/disable this check

	return nil
}
