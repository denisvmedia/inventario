package migrator

import (
	"context"
	"errors"
	"fmt"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/jackc/pgx/v5/pgconn"
	"ptah.run/dbschema"
	"ptah.run/migration/migrationfile"
	"ptah.run/migration/migrator"
)

// revisionStateFailed is the state Ptah's native revision table records for a
// migration whose up body failed. Ptah does not export it.
const revisionStateFailed = "failed"

// errRevisionRowChanged is returned when the revision row to remove no longer
// matches what was read under the migration lock.
var errRevisionRowChanged = errx.NewSentinel("the revision row changed after it was read")

// transientSQLStates are the SQLSTATEs of a failed statement that another
// attempt of the same migration can get past with nobody changing the data or
// the migration: each one names a conflict with another session, which ends
// when that session's transaction does. Only these remove the revision row.
// Any other failure keeps it, so the wrapper's retry stops on a dirty row and
// an operator reads the error, as it did before #3139: a migration that fails
// on the data or on its own SQL fails the same way on every attempt, and
// rerunning it for the whole retry budget only holds its locks longer.
//
// Left out on purpose:
//
//   - 57014 query_canceled. Most of Inventario's migrations set
//     `-- +ptah lock_timeout=3s` and `-- +ptah statement_timeout=30s`, so a wait
//     for a lock ends as 55P03 long before the statement timeout. A statement
//     that reaches the statement timeout ran for 30 seconds and runs that long
//     again: rerun 60 times, five seconds apart, it outlasts the setup Job's
//     activeDeadlineSeconds, and the killed attempt leaves its row pending.
//   - Class 53, insufficient resources. It holds failures a retry repeats, such
//     as 53200 out of shared memory for a migration that takes more locks than
//     max_locks_per_transaction allows, and 53100 disk_full.
//   - Class 08, connection exception. A connection lost during a statement
//     reaches the migrator as a driver error with no SQLSTATE, and what the
//     server did with the statement is not known.
var transientSQLStates = map[string]struct{}{
	// 40001 serialization_failure: a concurrent transaction changed rows this
	// one read or wrote.
	"40001": {},
	// 40P01 deadlock_detected: PostgreSQL ended this transaction to break a
	// deadlock with another session, such as a request of the release still
	// serving (#2416).
	"40P01": {},
	// 55P03 lock_not_available: the migration's lock_timeout ran out while
	// another session held a lock it needs, such as a long query or an open
	// transaction of the release still serving.
	"55P03": {},
}

// discardRolledBackFailure removes the revision row Ptah left for a migration
// whose transaction failed on a transient error and rolled back, and reports
// whether it removed one.
// failure is what Ptah's apply just returned; the caller still holds the
// migration lock.
//
// Ptah writes a revision row before it runs a migration and marks it failed
// when the body fails, and every later run refuses that row as dirty (#2416).
// When the body ran in one transaction that rolled back, the schema holds none
// of the migration and the row is the only thing in the way of a retry. Ptah's
// own MigrateUpOptions.DiscardRolledBackFailure removes the row only in the
// Atlas revision table format, and this migrator uses the native one, so the
// row is removed here (#3139).
//
// The row goes only when all of these hold:
//
//   - A statement of the body failed: failure is a
//     *migrator.MigrationExecutionError, inside the
//     *migrator.FailedMigrationError that names the migration. A failed
//     COMMIT is not one, and can leave the outcome unknown; neither is a
//     failure before the body started or after it finished.
//   - The server failed the statement with a SQLSTATE in transientSQLStates,
//     read from the *pgconn.PgError in the statement's error chain. A failure
//     with no PgError keeps the row.
//   - The body ran inside a transaction; see ranInATransaction. PostgreSQL
//     keeps none of the schema changes or rows of a transaction that never
//     reached COMMIT, and Ptah refuses a transactional body that commits on
//     its own before it runs.
//   - The row is the only dirty one, belongs to the migration the failure
//     names, and records an up run that failed at a named statement with no
//     statement applied and an outcome Ptah knows. Ptah refuses to start over
//     any dirty row, so a dirty row now is the one this run wrote.
//
// A migration that runs without a transaction commits each statement on its
// own. Its row stays dirty even when the first statement failed: that row reads
// exactly like a rolled-back one, and only the file's directive tells them
// apart.
func (m *Migrator) discardRolledBackFailure(
	ctx context.Context,
	conn *dbschema.DatabaseConnection,
	ptahMigrator *migrator.Migrator,
	failure error,
) (bool, error) {
	failed, ok := errors.AsType[*migrator.FailedMigrationError](failure)
	if !ok {
		return false, nil
	}
	statementErr, ok := errors.AsType[*migrator.MigrationExecutionError](failure)
	if !ok {
		return false, nil
	}
	pgErr, ok := errors.AsType[*pgconn.PgError](statementErr.Err)
	if !ok {
		return false, nil
	}
	if _, transient := transientSQLStates[pgErr.Code]; !transient {
		return false, nil
	}

	revisions, err := ptahMigrator.GetRevisions(ctx)
	if err != nil {
		return false, errxtrace.Wrap("failed to read schema_migrations after the failed migration", err)
	}
	revision, ok := soleDirtyRevision(revisions)
	if !ok || revision.Version != failed.Version || !failedWithNothingApplied(revision) {
		return false, nil
	}
	migration := migrationByVersion(ptahMigrator.MigrationProvider().Migrations(), revision.Version)
	if migration == nil || !ranInATransaction(migration, conn.Info().Dialect) {
		return false, nil
	}

	// The conditions repeat what the row read above says, so a row that is
	// not exactly that one is left alone.
	query := fmt.Sprintf(`DELETE FROM %s WHERE version = $1 AND state = $2 AND applied = 0`,
		ptahMigrator.MigrationsTableIdentifier())
	result, err := conn.ExecContext(ctx, query, revision.Version, revisionStateFailed)
	if err != nil {
		return false, errxtrace.Wrap(fmt.Sprintf("failed to remove the revision row of migration %d", revision.Version), err)
	}
	removed, err := result.RowsAffected()
	if err != nil {
		return false, errxtrace.Wrap(fmt.Sprintf("failed to remove the revision row of migration %d", revision.Version), err)
	}
	if removed != 1 {
		return false, errxtrace.Wrap(
			fmt.Sprintf("failed to remove the revision row of migration %d: %d rows matched", revision.Version, removed),
			errRevisionRowChanged,
		)
	}

	m.logger.WarnContext(ctx, "removed the revision row of a migration whose transaction rolled back, so a retry applies it again",
		"version", revision.Version,
		"description", revision.Description,
		"sqlstate", pgErr.Code,
		"error", revision.Error,
	)
	return true, nil
}

// soleDirtyRevision returns the dirty revision among revisions, and false when
// there is none or more than one.
func soleDirtyRevision(revisions []migrator.MigrationRevision) (migrator.MigrationRevision, bool) {
	var dirty []migrator.MigrationRevision
	for _, revision := range revisions {
		if revision.Dirty {
			dirty = append(dirty, revision)
		}
	}
	if len(dirty) != 1 {
		return migrator.MigrationRevision{}, false
	}
	return dirty[0], true
}

// failedWithNothingApplied reports whether revision records an up run of a
// migration body that failed at a statement it names, with none of its
// statements applied, and says so with certainty: a row whose statement outcome
// is unknown reads zero applied statements too, and a failed COMMIT names no
// statement.
func failedWithNothingApplied(revision migrator.MigrationRevision) bool {
	return revision.Direction == migrator.MigrationDirectionUp &&
		revision.State == revisionStateFailed &&
		revision.Applied == 0 &&
		revision.Total > 0 &&
		revision.ErrorStatement != "" &&
		!revision.StatementOutcomeUnknown()
}

// migrationByVersion returns the migration of version among migrations, and
// nil when there is none.
func migrationByVersion(migrations []*migrator.Migration, version int64) *migrator.Migration {
	for _, migration := range migrations {
		if migration.Version == version {
			return migration
		}
	}
	return nil
}

// ranInATransaction reports whether Ptah ran migration's up body inside one
// transaction.
//
// MigrateUp builds its Ptah migrator with NewFSMigrator and no options, so Ptah
// runs with tx-mode file, without WithOwnTransactions and without history
// replay, against PostgreSQL, whose DDL is transactional. Under those settings
// Ptah wraps every SQL file in its own transaction unless the file's directives
// select none: `-- +ptah no_transaction` or `-- atlas:txmode none`. The
// directives are read with Ptah's own parser, for the connection's dialect, as
// Ptah reads them before it runs the file. A directive that does not parse, or
// a migration built in Go rather than read from SQL, counts as no transaction.
func ranInATransaction(migration *migrator.Migration, dialect string) bool {
	if migration.UpSQL == "" || migration.UpTxMode == migrationfile.FileTxModeNone {
		return false
	}
	parsed := migrationfile.ParseFileTxModeForDialect("", migration.UpSQL, dialect)
	return parsed.Err == nil && parsed.Mode != migrationfile.FileTxModeNone
}
