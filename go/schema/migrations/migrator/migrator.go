package migrator

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"path/filepath"
	"slices"
	"strconv"
	"strings"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/go-extras/go-kit/must"
	"github.com/lib/pq"
	"ptah.run/dbschema"
	"ptah.run/migration/migrator"

	"go.5x5.cz/inventario/internal/urlerr"
	"go.5x5.cz/inventario/schema/dsnutil"
	"go.5x5.cz/inventario/schema/migrations"
)

// ErrSchemaLagsBinary is returned by VerifySchemaUpToDate when the binary
// holding the embedded migrations has a higher max version than what's
// recorded in the database's schema_migrations table. The most common cause
// is the docker-compose footgun documented in #1655: the migrate container
// shipped a stale binary whose embed.FS was missing migrations the app
// container's binary later expected.
var ErrSchemaLagsBinary = errx.NewSentinel("database schema lags the binary's embedded migrations")

// undefinedTableCode is PostgreSQL's SQLSTATE for a reference to a table that
// does not exist, which is how an uninitialized database answers a read of
// schema_migrations.
const undefinedTableCode = "42P01"

// ErrMissingExtension is returned by MigrateUp when a PostgreSQL extension the
// migrations depend on is not installed.
//
// Without it the failure surfaces from partway through the chain as
// `operator class "gin_trgm_ops" does not exist for access method "gin"`, naming
// neither the extension nor the step meant to install it. Extensions come from
// `inventario db bootstrap`, so a skipped bootstrap is the usual cause — notably
// `setupJob.bootstrap.enabled=false`.
var ErrMissingExtension = errx.NewSentinel("required PostgreSQL extension is not installed")

// ErrDirtyMigration is returned by MigrateUp when a previous attempt left a
// migration recorded as dirty and Ptah will not retry it automatically
// (#2416). It is a terminal condition: the caller's retry loop must stop and
// an operator has to fix the cause, then clear or reconcile the revision row by
// hand. A migration with a statement that failed inside its transaction on a
// transient conflict, a deadlock, a serialization failure or a lock timeout,
// never reaches here: MigrateUp removes its revision row when the failure
// happens, so the next attempt runs it again (#3139).
var ErrDirtyMigration = errx.NewSentinel("migration is recorded as dirty and cannot be retried automatically")

// ErrDuplicateTenantDomains is returned by MigrateUp when two or more tenants
// share a domain. The migration that makes tenants.domain unique (#2948)
// cannot be applied to such a database, so MigrateUp stops before it applies
// anything and names every shared domain with the slugs of its tenants.
var ErrDuplicateTenantDomains = errx.NewSentinel("tenants share a domain")

// ErrLegacyFileLinksNotMoved is returned by MigrateUp when files still keep
// their attachment in the legacy linked_entity_* columns, which a pending
// migration drops (#2898). v0.3.x moves those attachments into file_links when
// it starts. A database that skipped v0.3.x, or whose move has not finished,
// would lose every attachment still in the columns, so MigrateUp stops before
// it applies anything.
var ErrLegacyFileLinksNotMoved = errx.NewSentinel("files still have attachments in the legacy link columns")

// ErrMigrationGap is returned by MigrateUp when the database records
// migrations newer than every migration this binary embeds, yet one of the
// binary's own migrations is not applied. A release applies every migration
// before its own, so no release leaves a database in this state, and an older
// binary cannot tell what its schema holds.
var ErrMigrationGap = errx.NewSentinel("the database records newer migrations but not every migration of this binary")

// ErrMigrationHistoryMismatch classifies every MigrateUp refusal of a history
// this binary's migrations cannot account for: ErrMigrationGap, an applied
// migration whose file changed, an applied migration older than the binary's
// newest that has no file here, and a pending migration older than the newest
// applied one. Like ErrDirtyMigration it is terminal: the history stays the
// same however often the caller retries, so the answer does too.
var ErrMigrationHistoryMismatch = errx.NewSentinel("the database's migration history does not match this binary's migrations")

// requiredExtensions are the extensions the migration chain cannot run without.
// pg_trgm supplies gin_trgm_ops for the trigram indexes on commodities, files and tags.
var requiredExtensions = []string{"pg_trgm"}

type Args struct {
	DryRun bool
}

// Migrator provides a simple interface to Ptah's migration capabilities
type Migrator struct {
	// dbURL is the DSN as given. The check and the log lines take it as it
	// is; connURL gives the form the drivers get.
	dbURL  string
	logger *slog.Logger
	migFS  fs.FS
}

// New creates a new Ptah-based migrator
//
// Parameters:
//   - dbURL:    PostgreSQL database connection string
func New(dbURL string, migFS fs.FS) *Migrator {
	return &Migrator{
		dbURL:  dbURL,
		logger: slog.Default(),
		migFS:  migFS,
	}
}

func NewWithFallback(dbURL, fallbackDir string) *Migrator {
	var migFS fs.FS
	if migrations.HasEmbeddedMigrations() {
		migFS = must.Must(migrations.EmbeddedMigrationsFS())
	} else {
		migFS = migrations.MigrationsFS(fallbackDir)
	}
	return New(dbURL, migFS)
}

func (m *Migrator) SetLogger(logger *slog.Logger) *Migrator {
	tmp := *m
	tmp.logger = logger
	return &tmp
}

// MigrateUp applies the pending migrations of m's migration filesystem.
//
// A database a newer release migrated is accepted as it is: when every
// migration the database records and this binary does not embed is newer than
// the binary's newest, and every embedded migration is applied, MigrateUp logs
// a warning and applies nothing. That is what lets an older release roll back
// over a newer schema; see acceptNewerSchema.
func (m *Migrator) MigrateUp(ctx context.Context, args Args) error {
	dsn, err := m.connURL()
	if err != nil {
		return err
	}

	m.logger.InfoContext(ctx, "Applying migrations up", "db_url", dsnutil.Redact(m.dbURL), "dry_run", args.DryRun)

	if args.DryRun {
		m.logger.InfoContext(ctx, "Dry run mode enabled - no actual changes will be made")
	}

	// Connect to database using standard ptah approach
	// When using a shared pool, we still create a separate connection for migrations
	// but the pool limits will prevent connection exhaustion
	conn, err := dbschema.ConnectToDatabase(ctx, dsn)
	if err != nil {
		return errxtrace.Wrap("failed to connect to database", err)
	}
	defer conn.Close()

	if args.DryRun {
		// On a dry-run connection Ptah writes nothing, its revision table
		// included, and takes no lock.
		conn.SchemaWriter().SetDryRun(true)
	}

	ptahMigrator, err := migrator.NewFSMigrator(conn, m.migFS)
	if err != nil {
		return errxtrace.Wrap("failed to create Ptah migrator", err)
	}

	// The lock covers everything from the first read of the revision table to
	// the check after the apply, so a concurrent run of another release cannot
	// change the history between the decision and the work. Ptah's own apply
	// runs under the held lock and does not take it again.
	return ptahMigrator.HoldMigrationLock(ctx, "migrate up", func(ctx context.Context) error {
		return m.migrateUpLocked(ctx, conn, ptahMigrator, args)
	})
}

// migrateUpLocked is MigrateUp once the migration lock is held.
func (m *Migrator) migrateUpLocked(ctx context.Context, conn *dbschema.DatabaseConnection, ptahMigrator *migrator.Migrator, args Args) error {
	embedded := ptahMigrator.MigrationProvider().Migrations()
	newer, err := m.newerMigrationsApplied(ctx, embedded)
	if err != nil {
		return err
	}
	if len(newer) > 0 {
		// Nothing is pending, so the checks below, which guard a pending
		// migration, have nothing to guard.
		return m.acceptNewerSchema(ctx, conn, embedded, newer)
	}

	// A missing extension is a setup problem. Reporting it here names the extension
	// rather than failing later on whatever operator class it supplied.
	if err := m.verifyExtensions(ctx); err != nil {
		return err
	}

	// Rows written before tenants.domain was unique can share a domain, and
	// the unique index cannot be built over them. Reporting them here names
	// the tenants to fix rather than failing on the index.
	if err := m.verifyTenantDomainsUnique(ctx); err != nil {
		return err
	}

	// A database that skipped v0.3.x still has its file attachments in the
	// columns a pending migration drops. Stopping here keeps them.
	if err := m.verifyLegacyFileLinksMoved(ctx); err != nil {
		return err
	}

	// Use file-based migrations from the provided filesystem
	fmt.Println("Using file-based migrations...")

	// Apply migrations.
	//
	// A dry run makes the same call on its dry-run connection, so it refuses
	// what the real run refuses (a dirty migration, a gap, a changed or
	// unknown migration) and logs the statements it would run instead of
	// running them.
	if err := ptahMigrator.MigrateUp(ctx); err != nil {
		return m.migrateUpFailure(ctx, conn, ptahMigrator, args, err)
	}

	if args.DryRun {
		m.logger.InfoContext(ctx, "Dry run completed successfully")
		return nil
	}

	// Defense in depth (#1655): after a successful MigrateUp the highest
	// version recorded in schema_migrations should equal the highest version
	// embedded in this binary. If it doesn't — ptah returned success but the
	// version stored in schema_migrations is lower than the binary expects —
	// surface it loudly rather than letting the caller assume the DB is fully
	// migrated.
	if err := m.verifyAgainst(ctx, ptahMigrator); err != nil {
		return errxtrace.Wrap("post-migrate schema verification failed", err)
	}

	m.logger.InfoContext(ctx, "Migrations completed successfully")
	return nil
}

// migrateUpFailure classifies the error of Ptah's apply for the caller's retry
// loop, which retries a failure and stops on a refusal a retry cannot change.
//
// A migration with a statement that failed inside its transaction on a
// transient conflict, a deadlock, a serialization failure or a lock timeout,
// has its revision row removed first, so the retry applies it again (#3139); see
// discardRolledBackFailure and transientSQLStates. Any other failed migration
// keeps its dirty row, and the retry stops on it with ErrDirtyMigration.
func (m *Migrator) migrateUpFailure(
	ctx context.Context,
	conn *dbschema.DatabaseConnection,
	ptahMigrator *migrator.Migrator,
	args Args,
	err error,
) error {
	if migrator.IsDirtyMigration(err) {
		// Retrying is pointless from here: a previous attempt left the
		// migration's row unfinished. Either nobody can tell how much of it
		// applied (a body that ran without a transaction, a failed commit, a
		// killed process), or its transaction rolled back on an error the
		// retry would repeat, such as duplicate rows under a new unique index.
		// Say so, so the caller stops burning its retry budget on a decided
		// outcome.
		return errxtrace.Wrap(
			"a previous attempt failed in this migration and left its revision row; "+
				"fix the cause, then clear or reconcile the row by hand — retrying will not clear it",
			errors.Join(ErrDirtyMigration, err),
		)
	}
	if refusesHistory(err) {
		return errxtrace.Wrap("failed to run migrations", err, ErrMigrationHistoryMismatch)
	}
	if args.DryRun {
		return errxtrace.Wrap("failed to run migrations", err)
	}
	discarded, discardErr := m.discardRolledBackFailure(ctx, conn, ptahMigrator, err)
	if discardErr != nil {
		return errxtrace.Wrap("failed to run migrations", errors.Join(err, discardErr))
	}
	if discarded {
		return errxtrace.Wrap("failed to run migrations; the migration's transaction rolled back "+
			"and its revision row was removed, so a retry applies it again", err)
	}
	return errxtrace.Wrap("failed to run migrations", err)
}

// newerMigrationsApplied returns the migrations the database records as
// applied that this binary does not embed, when the database is ahead of the
// binary: each of them is newer than the binary's newest migration, every
// embedded migration is applied, and no revision is unfinished.
//
// Any other history returns nil and goes on to Ptah, which refuses it there:
// an unfinished revision as dirty, and an applied migration with no file that
// is older than the binary's newest as a migration this directory cannot
// account for. A database whose newer migrations sit above an embedded
// migration that is not applied returns ErrMigrationGap.
func (m *Migrator) newerMigrationsApplied(ctx context.Context, embedded []*migrator.Migration) ([]int64, error) {
	if len(embedded) == 0 {
		return nil, nil
	}

	db, err := m.open()
	if err != nil {
		return nil, errxtrace.Wrap("failed to connect to database", err)
	}
	defer db.Close()

	applied, unfinished, err := readRevisionStates(ctx, db)
	if err != nil {
		return nil, errxtrace.Wrap("failed to read schema_migrations", err)
	}
	if unfinished {
		return nil, nil
	}

	held := make(map[int64]bool, len(embedded))
	for _, migration := range embedded {
		held[migration.Version] = true
	}
	embedMax := embedded[len(embedded)-1].Version

	var newer []int64
	for version := range applied {
		if held[version] {
			continue
		}
		if version < embedMax {
			return nil, nil
		}
		newer = append(newer, version)
	}
	if len(newer) == 0 {
		return nil, nil
	}
	slices.Sort(newer)

	for _, migration := range embedded {
		if applied[migration.Version] {
			continue
		}
		m.logger.ErrorContext(ctx, "the database records newer migrations but not every migration of this binary",
			"missing_version", migration.Version,
			"newer_versions", joinVersions(newer),
		)
		return nil, errxtrace.ClassifyNew(
			fmt.Sprintf("migration %d of this binary is not applied, yet the database records newer migrations "+
				"this binary does not have (%s). No release leaves a database in this state, so this binary "+
				"cannot tell what the schema holds: restore the backup taken before the upgrade, or reconcile "+
				"schema_migrations with the schema by hand",
				migration.Version, joinVersions(newer)),
			ErrMigrationGap,
			ErrMigrationHistoryMismatch,
		)
	}
	return newer, nil
}

// readRevisionStates returns the versions schema_migrations records as
// applied, and whether any row is in another state: a migration Ptah started
// and did not finish. A database without the table has neither.
//
// It reads the native layout with its own SELECT, as readAppliedVersion does,
// so that the decision costs one query and writes nothing, the dry run
// included; Ptah's reads initialize the revision table first.
func readRevisionStates(ctx context.Context, db *sql.DB) (applied map[int64]bool, unfinished bool, err error) {
	rows, err := db.QueryContext(ctx, `SELECT version, state FROM schema_migrations`)
	if err != nil {
		if isUndefinedTable(err) {
			return nil, false, nil
		}
		return nil, false, err
	}
	defer rows.Close()

	applied = make(map[int64]bool)
	for rows.Next() {
		var version int64
		var state string
		if err := rows.Scan(&version, &state); err != nil {
			return nil, false, err
		}
		if state == "applied" {
			applied[version] = true
		} else {
			unfinished = true
		}
	}
	return applied, unfinished, rows.Err()
}

// acceptNewerSchema checks what this binary can check of a database a newer
// release migrated, and applies nothing.
//
// Each release's migrations keep working with the previous release's code
// (expand-contract, PRODUCTION.md Appendix C), so the previous release runs
// on the newer schema, and rolling the image back needs no restore. What this
// binary can check is that the migrations it shares with the database are the
// ones it carries, which Ptah does by comparing their checksums. Ptah would
// also refuse the newer migrations for having no file here. That is the one
// check left out, by giving Ptah the same migrations through a provider that
// does not claim to be the whole history.
//
// The check runs on a dry-run connection in a real run too. Ptah's
// verification first brings the revision table to the layout this binary
// knows, which can alter it; a dry-run connection only reads it, so an older
// binary leaves a table a newer release wrote as it is.
func (m *Migrator) acceptNewerSchema(ctx context.Context, conn *dbschema.DatabaseConnection, embedded []*migrator.Migration, newer []int64) error {
	writer := conn.SchemaWriter()
	wasDryRun := writer.IsDryRun()
	writer.SetDryRun(true)
	defer writer.SetDryRun(wasDryRun)

	shared := migrator.NewMigrator(conn, migrator.NewRegisteredMigrationProvider(embedded...))
	if _, err := shared.VerifyAppliedChecksums(ctx); err != nil {
		const msg = "a newer release migrated this database, and a migration this binary shares with it " +
			"does not match this binary's file"
		if refusesHistory(err) {
			return errxtrace.Wrap(msg, err, ErrMigrationHistoryMismatch)
		}
		return errxtrace.Wrap(msg, err)
	}

	m.logger.WarnContext(ctx, "schema_migrations records migrations newer than the binary's embedded migrations: "+
		"a newer release migrated this database. Every migration of this binary is applied, so nothing is applied, "+
		"and this release runs on the newer schema",
		"newer_versions", joinVersions(newer),
		"embedded_max_version", embedded[len(embedded)-1].Version,
	)
	return nil
}

// refusesHistory reports whether err is Ptah's refusal of the recorded history:
// an applied migration with no file, an applied migration whose file changed,
// or a pending migration older than the newest applied one. A failure to read
// the history, or to reach the database, is none of these.
func refusesHistory(err error) bool {
	if _, ok := errors.AsType[*migrator.MissingMigrationError](err); ok {
		return true
	}
	if _, ok := errors.AsType[*migrator.ChecksumMismatchError](err); ok {
		return true
	}
	_, ok := errors.AsType[*migrator.OutOfOrderError](err)
	return ok
}

// joinVersions lists migration versions for a message.
func joinVersions(versions []int64) string {
	parts := make([]string, len(versions))
	for i, version := range versions {
		parts[i] = strconv.FormatInt(version, 10)
	}
	return strings.Join(parts, ", ")
}

// verifyExtensions reports the extensions in requiredExtensions that the target
// database does not have, as ErrMissingExtension. It reads pg_extension rather
// than probing an operator class so the error names the thing to install.
func (m *Migrator) verifyExtensions(ctx context.Context) error {
	db, err := m.open()
	if err != nil {
		return errxtrace.Wrap("failed to connect to database", err)
	}
	defer db.Close()

	var missing []string
	for _, name := range requiredExtensions {
		var installed bool
		err := db.QueryRowContext(ctx,
			"SELECT EXISTS (SELECT 1 FROM pg_extension WHERE extname = $1)", name,
		).Scan(&installed)
		if err != nil {
			return errxtrace.Wrap("failed to read installed extensions", err)
		}
		if !installed {
			missing = append(missing, name)
		}
	}
	if len(missing) == 0 {
		return nil
	}

	m.logger.ErrorContext(ctx, "required PostgreSQL extension is missing — bootstrap has not run against this database",
		"missing", strings.Join(missing, ", "),
	)

	return errxtrace.Wrap(
		fmt.Sprintf("%s: run `inventario db bootstrap apply` with a privileged DSN, "+
			"or install it out of band if your platform manages extensions",
			strings.Join(missing, ", ")),
		ErrMissingExtension,
	)
}

// verifyTenantDomainsUnique reports the domains that more than one tenant has,
// as ErrDuplicateTenantDomains. A database without a tenants table has none.
// The check runs on every MigrateUp: once the unique index exists it finds
// nothing, and reading the tenants table costs little.
func (m *Migrator) verifyTenantDomainsUnique(ctx context.Context) error {
	db, err := m.open()
	if err != nil {
		return errxtrace.Wrap("failed to connect to database", err)
	}
	defer db.Close()

	var hasTenants bool
	if err := db.QueryRowContext(ctx, "SELECT to_regclass('tenants') IS NOT NULL").Scan(&hasTenants); err != nil {
		return errxtrace.Wrap("failed to look for the tenants table", err)
	}
	if !hasTenants {
		return nil
	}

	rows, err := db.QueryContext(ctx, `
		SELECT domain, string_agg(slug, ', ' ORDER BY slug)
		FROM tenants
		WHERE domain IS NOT NULL
		GROUP BY domain
		HAVING count(*) > 1
		ORDER BY domain`)
	if err != nil {
		return errxtrace.Wrap("failed to look for tenants that share a domain", err)
	}
	defer rows.Close()

	var shared []string
	for rows.Next() {
		var domain, slugs string
		if err := rows.Scan(&domain, &slugs); err != nil {
			return errxtrace.Wrap("failed to read a shared tenant domain", err)
		}
		shared = append(shared, fmt.Sprintf("%q (tenants %s)", domain, slugs))
	}
	if err := rows.Err(); err != nil {
		return errxtrace.Wrap("failed to look for tenants that share a domain", err)
	}
	if len(shared) == 0 {
		return nil
	}

	m.logger.ErrorContext(ctx, "tenants share a domain, so tenants.domain cannot be made unique",
		"domains", strings.Join(shared, "; "),
	)

	return errxtrace.ClassifyNew(
		fmt.Sprintf("tenants share a domain, so tenants.domain cannot be made unique: %s. "+
			"Leave each domain with one tenant: give the others another domain or none, "+
			"with `inventario tenants update <slug> --domain=<domain>` (`--domain=` removes it) "+
			"or on the tenant's page in the back office, then run the migrations again",
			strings.Join(shared, "; ")),
		ErrDuplicateTenantDomains,
	)
}

// legacyFileLinksQuery counts the files whose attachment is still in the legacy
// columns: the rows the v0.3.x move picks up and empties. PRODUCTION.md gives
// operators the same query.
const legacyFileLinksQuery = "SELECT count(*) FROM files WHERE COALESCE(linked_entity_type, '') <> ''"

// verifyLegacyFileLinksMoved reports the files whose attachment is still in the
// legacy files.linked_entity_* columns, as ErrLegacyFileLinksNotMoved. Once
// the columns are gone it finds nothing, so every later MigrateUp pays one
// catalog lookup for it.
func (m *Migrator) verifyLegacyFileLinksMoved(ctx context.Context) error {
	db, err := m.open()
	if err != nil {
		return errxtrace.Wrap("failed to connect to database", err)
	}
	defer db.Close()

	var hasColumns bool
	err = db.QueryRowContext(ctx, `
		SELECT EXISTS (
			SELECT 1 FROM pg_attribute
			WHERE attrelid = to_regclass('files')
				AND attname = 'linked_entity_type'
				AND NOT attisdropped
		)`).Scan(&hasColumns)
	if err != nil {
		return errxtrace.Wrap("failed to look for the legacy file link columns", err)
	}
	if !hasColumns {
		return nil
	}

	count, err := countLegacyFileLinks(ctx, db)
	if err != nil {
		return errxtrace.Wrap("failed to count the files with a legacy link", err)
	}
	if count == 0 {
		return nil
	}

	m.logger.ErrorContext(ctx, "files still have attachments in the legacy link columns, which a pending migration drops",
		"files", count,
	)

	noun := "files"
	if count == 1 {
		noun = "file"
	}
	return errxtrace.ClassifyNew(
		fmt.Sprintf("the legacy columns files.linked_entity_type and files.linked_entity_id still hold the attachments "+
			"of %d %s, and a pending migration drops them. v0.3.x moves these attachments into file_links when it "+
			"starts: run v0.3.0 until `%s` returns 0, then run the migrations again",
			count, noun, legacyFileLinksQuery),
		ErrLegacyFileLinksNotMoved,
	)
}

// countLegacyFileLinks runs legacyFileLinksQuery with row_security off. The
// migration role owns files and sees every row either way; a role that row
// security would filter, such as an application DSN given to a dry run, gets
// an error instead of a count of zero.
func countLegacyFileLinks(ctx context.Context, db *sql.DB) (int64, error) {
	tx, err := db.BeginTx(ctx, &sql.TxOptions{ReadOnly: true})
	if err != nil {
		return 0, err
	}
	defer func() { _ = tx.Rollback() }()

	if _, err := tx.ExecContext(ctx, "SET LOCAL row_security = off"); err != nil {
		return 0, err
	}
	var count int64
	if err := tx.QueryRowContext(ctx, legacyFileLinksQuery).Scan(&count); err != nil {
		return 0, err
	}
	return count, nil
}

// VerifySchemaUpToDate opens its own connection to compare the binary's
// embedded migrations against schema_migrations.version in the database.
// It returns ErrSchemaLagsBinary when the DB is behind. Designed to be
// called from non-migrator entry points (e.g. app startup) so a stale
// docker-compose migrate container can't quietly leave the app running
// against a half-migrated schema (#1655).
func (m *Migrator) VerifySchemaUpToDate(ctx context.Context) error {
	db, err := m.open()
	if err != nil {
		return errxtrace.Wrap("failed to open database", err)
	}
	defer db.Close()

	dbVersion, err := readAppliedVersion(ctx, db)
	if err != nil {
		return errxtrace.Wrap("failed to read schema_migrations.version", err)
	}

	return m.verifyVersion(dbVersion)
}

// readAppliedVersion returns the highest successfully applied migration
// version, or 0 when the metadata table is absent.
//
// It reads the table with its own SELECT rather than asking Ptah, because the
// caller here is the application and the application does not own
// schema_migrations — the migration role does, and that split is the point of
// having two roles. Ptah refuses to touch a metadata table the connection does
// not own, and refuses it on reads too, for a good reason: a foreign table can
// carry a policy or a default expression that the planner evaluates, so
// reading someone else's table can run their code. Our read is of one BIGINT
// column from a table the schema owner created, which is a judgement we can
// make and Ptah cannot (#2707).
//
// This replaces the dry-run workaround from #2577, which existed because
// Ptah's Initialize issues CREATE TABLE IF NOT EXISTS and PostgreSQL checks
// the schema's CREATE privilege before the IF NOT EXISTS short-circuits. Not
// entering Initialize at all settles both problems.
//
// The predicate mirrors Ptah's GetCurrentVersion for the native layout: the
// maximum `version` among rows whose `state` is `applied`, so a dirty row left
// by a failed migration does not read as progress.
func readAppliedVersion(ctx context.Context, db *sql.DB) (int64, error) {
	var version int64
	err := db.QueryRowContext(ctx,
		`SELECT COALESCE(MAX(version), 0) FROM schema_migrations WHERE state = 'applied'`,
	).Scan(&version)
	switch {
	case err == nil:
		return version, nil
	case isUndefinedTable(err):
		// No metadata table yet: nothing has been applied, which is the same
		// answer Ptah gives for an uninitialized database.
		return 0, nil
	default:
		return 0, err
	}
}

// isUndefinedTable reports whether err is PostgreSQL's undefined_table
// (42P01). Matching the SQLSTATE rather than the message keeps this working
// across server locales.
func isUndefinedTable(err error) bool {
	pqErr, ok := errors.AsType[*pq.Error](err)
	return ok && pqErr.Code == undefinedTableCode
}

// verifyAgainst compares the max embedded migration version against the DB's
// schema_migrations.version (current_version, the highest applied) via the
// provided ptah migrator. Used by MigrateUp's post-apply check, where the
// connection is the migration role and therefore owns the metadata table.
//
// VerifySchemaUpToDate deliberately does not come through here — see
// readAppliedVersion for why the application reads the version itself.
func (m *Migrator) verifyAgainst(ctx context.Context, ptahMigrator *migrator.Migrator) error {
	dbVersion, err := ptahMigrator.GetCurrentVersion(ctx)
	if err != nil {
		return errxtrace.Wrap("failed to read schema_migrations.version", err)
	}

	return m.verifyVersion(int64(dbVersion))
}

// verifyVersion compares a version already read from the database against the
// highest version embedded in this binary.
func (m *Migrator) verifyVersion(dbVersion int64) error {
	embedMax, err := migrations.MaxVersion(m.migFS)
	if err != nil {
		return errxtrace.Wrap("failed to inspect embedded migrations", err)
	}
	if embedMax == 0 {
		// Nothing embedded — either pre-migration dev workflow or a test
		// fixture. Nothing to verify against.
		return nil
	}

	return compareSchemaVersion(m.logger, dbVersion, embedMax)
}

// compareSchemaVersion is the pure decision arm of verifyAgainst, split out
// for unit testing. dbVersion is what schema_migrations reports; embedMax is
// the highest version we have embedded in the binary.
func compareSchemaVersion(logger *slog.Logger, dbVersion, embedMax int64) error {
	switch {
	case dbVersion < embedMax:
		logger.Error("schema_migrations.version is behind the binary's embedded migrations — most likely a stale migrate image (see #1655)",
			"db_version", dbVersion,
			"embedded_max_version", embedMax,
		)
		return errxtrace.Wrap(
			fmt.Sprintf("db version %d, embedded max %d", dbVersion, embedMax),
			ErrSchemaLagsBinary,
		)
	case dbVersion > embedMax:
		// A newer release migrated the database and the binary was rolled
		// back. Each release's migrations keep working with the previous
		// release's code, so this binary serves the newer schema, as MigrateUp
		// accepts it (acceptNewerSchema). Worth a warning, not a refusal.
		logger.Warn("schema_migrations.version is ahead of the binary's embedded migrations",
			"db_version", dbVersion,
			"embedded_max_version", embedMax,
		)
	}
	return nil
}

// ResetDatabase drops all tables and recreates the schema from scratch
func (m *Migrator) ResetDatabase(ctx context.Context, args Args, confirm bool) error {
	if args.DryRun {
		fmt.Println("=== DRY RUN MODE ===")
		fmt.Println("No actual changes will be made to the database")
		fmt.Println()
	}

	// First drop all tables
	err := m.DropTables(ctx, args.DryRun, confirm)
	if err != nil {
		return errxtrace.Wrap("failed to drop database tables", err)
	}

	if args.DryRun {
		fmt.Println("After dropping tables, would apply all migrations...")
		fmt.Println("✅ Dry run completed successfully!")
		return nil
	}

	fmt.Println()
	fmt.Println("=== RECREATING SCHEMA ===")
	fmt.Println("Applying all migrations from scratch...")
	fmt.Println()

	// Then apply all migrations
	err = m.MigrateUp(ctx, Args{
		DryRun: args.DryRun,
	})
	if err != nil {
		return errxtrace.Wrap("failed to recreate schema", err)
	}

	fmt.Println("✅ Database reset completed successfully!")
	return nil
}

// DropTables drops all tables, indexes, and constraints
//
//revive:disable-next-line:flag-parameter CLI flags are appropriate
func (m *Migrator) DropTables(ctx context.Context, dryRun bool, confirm bool) error {
	if dryRun {
		fmt.Println("=== DRY RUN MODE ===")
		fmt.Println("No actual changes will be made to the database")
		fmt.Println()
	}

	// Create direct database connection for drop operations
	db, err := m.open()
	if err != nil {
		return errxtrace.Wrap("failed to connect to database", err)
	}
	defer db.Close()

	// Test the connection
	if err := db.PingContext(ctx); err != nil {
		return errxtrace.Wrap("failed to ping database", err)
	}

	// Get list of all tables
	tables, err := m.getAllTables(ctx, db)
	if err != nil {
		return errxtrace.Wrap("failed to get table list", err)
	}

	if len(tables) == 0 {
		fmt.Println("No tables found in database.")
		return nil
	}

	fmt.Printf("Found %d tables to drop:\n", len(tables))
	for _, table := range tables {
		fmt.Printf("  - %s\n", table)
	}
	fmt.Println()

	// Confirmation prompt
	if !confirm && !dryRun {
		fmt.Print("⚠️  WARNING: This will DELETE ALL DATA and SCHEMA in the database!\n")
		fmt.Print("Are you sure you want to continue? (type 'yes' to confirm): ")

		var response string
		fmt.Scanln(&response)

		if response != "yes" {
			fmt.Println("Operation cancelled.")
			return nil
		}
		fmt.Println()
	}

	if dryRun {
		fmt.Println("Would drop all tables and their data...")
		fmt.Println("✅ Dry run completed successfully!")
		return nil
	}

	// Drop all tables
	fmt.Println("Dropping all tables...")
	err = m.dropAllTables(ctx, db, tables)
	if err != nil {
		return errxtrace.Wrap("failed to drop tables", err)
	}

	fmt.Println("✅ All tables dropped successfully!")
	return nil
}

//revive:disable-next-line:flag-parameter CLI flags are appropriate
func (m *Migrator) DropDatabase(ctx context.Context, dryRun bool, confirm bool) error {
	if dryRun {
		fmt.Println("=== DRY RUN MODE ===")
		fmt.Println("No actual changes will be made to the database")
		fmt.Println()
	}

	// Parse the database URL to extract database name and connection info
	dbName, adminDSN, err := m.parsePostgreSQLDSN()
	if err != nil {
		return errxtrace.Wrap("failed to parse database DSN", err)
	}

	m.logger.InfoContext(ctx, "Preparing to drop database", "database", dbName, "dry_run", dryRun)

	fmt.Printf("Target database: %s\n", dbName)
	fmt.Println()

	// Confirmation prompt
	if !confirm && !dryRun {
		fmt.Print("⚠️  WARNING: This will COMPLETELY DELETE the entire database and ALL its data!\n")
		fmt.Print("This operation cannot be undone!\n")
		fmt.Print("Are you sure you want to continue? (type 'yes' to confirm): ")

		var response string
		fmt.Scanln(&response)

		if response != "yes" {
			fmt.Println("Operation cancelled.")
			return nil
		}
		fmt.Println()
	}

	if dryRun {
		fmt.Printf("Would drop database: %s\n", dbName)
		fmt.Println("✅ Dry run completed successfully!")
		return nil
	}

	// Connect to the postgres database (not the target database) to perform the drop
	db, err := openDB(adminDSN)
	if err != nil {
		return errxtrace.Wrap("failed to connect to PostgreSQL admin database", err)
	}
	defer db.Close()

	// Test the connection
	if err := db.PingContext(ctx); err != nil {
		return errxtrace.Wrap("failed to ping PostgreSQL admin database", err)
	}

	// Terminate all connections to the target database
	fmt.Printf("Terminating connections to database: %s\n", dbName)
	terminateSQL := `
		SELECT pg_terminate_backend(pid)
		FROM pg_stat_activity
		WHERE datname = $1 AND pid <> pg_backend_pid()`

	_, err = db.ExecContext(ctx, terminateSQL, dbName)
	if err != nil {
		// Don't fail if we can't terminate connections - the drop might still work
		fmt.Printf("Warning: Failed to terminate connections: %v\n", err)
	}

	// Drop the database
	fmt.Printf("Dropping database: %s\n", dbName)
	dropSQL := fmt.Sprintf("DROP DATABASE IF EXISTS %s", dbName)
	_, err = db.ExecContext(ctx, dropSQL)
	if err != nil {
		return errxtrace.Wrap("failed to drop database", err, errx.Attrs("db_name", dbName))
	}

	fmt.Println("✅ Database dropped successfully!")
	return nil
}

// PrintMigrationStatus prints detailed migration status information
func (m *Migrator) PrintMigrationStatus(ctx context.Context, verbose bool) error { //revive:disable:flag-parameter
	fmt.Println("=== MIGRATION STATUS ===")
	fmt.Printf("Database: %s\n", dsnutil.Redact(m.dbURL))
	fmt.Println("Schema source: File system")
	fmt.Println()

	// Check if migration files exist
	entries, err := fs.ReadDir(m.migFS, ".")
	if err != nil || len(entries) == 0 {
		fmt.Println("Status: ⚠️  No migration files found")
		fmt.Println("Use 'migrate generate --initial' to create initial migration.")
		return nil
	}

	fmt.Printf("Status: ✅ Migration files found (%d files)\n", len(entries))

	if verbose {
		fmt.Println("\nMigration files:")
		for _, entry := range entries {
			if !entry.IsDir() && filepath.Ext(entry.Name()) == ".sql" {
				fmt.Printf("  - %s\n", entry.Name())
			}
		}
	}

	return nil
}

// getAllTables gets a list of all user tables in the database
func (m *Migrator) getAllTables(ctx context.Context, db *sql.DB) ([]string, error) {
	query := `
		SELECT tablename
		FROM pg_tables
		WHERE schemaname = 'public'
		ORDER BY tablename`

	rows, err := db.QueryContext(ctx, query)
	if err != nil {
		return nil, errxtrace.Wrap("failed to query tables", err)
	}
	defer rows.Close()

	var tables []string
	for rows.Next() {
		var tableName string
		if err := rows.Scan(&tableName); err != nil {
			return nil, errxtrace.Wrap("failed to scan table name", err)
		}
		tables = append(tables, tableName)
	}

	if err := rows.Err(); err != nil {
		return nil, errxtrace.Wrap("error iterating table rows", err)
	}

	return tables, nil
}

// dropAllTables drops all tables in the correct order (handling foreign key constraints)
func (m *Migrator) dropAllTables(ctx context.Context, db *sql.DB, tables []string) error {
	// Drop all tables with CASCADE to handle foreign key constraints
	for _, table := range tables {
		fmt.Printf("Dropping table: %s\n", table)

		dropSQL := fmt.Sprintf("DROP TABLE IF EXISTS %s CASCADE", table)
		_, err := db.ExecContext(ctx, dropSQL)
		if err != nil {
			return errxtrace.Wrap("failed to drop table", err, errx.Attrs("table", table))
		}
	}

	// Also drop any remaining sequences that might be left over
	fmt.Println("Cleaning up sequences...")
	cleanupSQL := `
		DO $$
		DECLARE
			seq_name TEXT;
		BEGIN
			FOR seq_name IN
				SELECT sequence_name
				FROM information_schema.sequences
				WHERE sequence_schema = 'public'
			LOOP
				EXECUTE 'DROP SEQUENCE IF EXISTS ' || seq_name || ' CASCADE';
			END LOOP;
		END $$;`

	_, err := db.ExecContext(ctx, cleanupSQL)
	if err != nil {
		// Don't fail if sequence cleanup fails - it's not critical
		fmt.Printf("Warning: Failed to clean up sequences: %v\n", err)
	}

	return nil
}

// parsePostgreSQLDSN parses a PostgreSQL DSN and returns the database name and an admin DSN
// that connects to the 'postgres' database for administrative operations
func (m *Migrator) parsePostgreSQLDSN() (dbName string, adminDSN string, err error) {
	dsn, err := m.connURL()
	if err != nil {
		return "", "", err
	}
	parsed, err := urlerr.Parse(dsn)
	if err != nil {
		return "", "", errxtrace.Wrap("failed to parse database URL", err)
	}

	// Validate that this is a PostgreSQL DSN
	if parsed.Scheme != "postgres" && parsed.Scheme != "postgresql" {
		return "", "", fmt.Errorf("unsupported database scheme: %s (only PostgreSQL is supported)", parsed.Scheme)
	}

	// Extract database name from path (remove leading slash)
	dbName = strings.TrimPrefix(parsed.Path, "/")
	if dbName == "" {
		return "", "", fmt.Errorf("database name not found in DSN path")
	}

	// Create admin DSN by replacing the database name with 'postgres'
	adminURL := *parsed
	adminURL.Path = "/postgres"
	adminDSN = adminURL.String()

	return dbName, adminDSN, nil
}

// connURL checks the DSN as given and returns it without the pgxpool query
// parameters, which lib/pq and pgx.Connect would send to the server. The
// check comes first: stripping re-encodes the query, and an "@" a password
// spilled into it reads as %40 afterward.
func (m *Migrator) connURL() (string, error) {
	if err := urlerr.CheckDatabaseURL(m.dbURL); err != nil {
		return "", err
	}
	return dsnutil.StripPGXPoolParams(m.dbURL), nil
}

// open opens the database at connURL with lib/pq.
func (m *Migrator) open() (*sql.DB, error) {
	dsn, err := m.connURL()
	if err != nil {
		return nil, err
	}
	return openDB(dsn)
}

// openDB opens dsn with lib/pq. lib/pq parses a URL DSN on first use and
// returns the error of url.Parse, which quotes the DSN, password included.
// Checking it here first returns that error without the DSN, and refuses a
// DSN whose password spilled past the host (urlerr.CheckDatabaseURL).
func openDB(dsn string) (*sql.DB, error) {
	if err := urlerr.CheckDatabaseURL(dsn); err != nil {
		return nil, err
	}
	return sql.Open("postgres", dsn)
}
