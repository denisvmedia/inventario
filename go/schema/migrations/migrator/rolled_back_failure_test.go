package migrator_test

import (
	"bytes"
	"context"
	"database/sql"
	"errors"
	"fmt"
	"log/slog"
	"testing"
	"testing/fstest"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5/pgconn"

	"go.5x5.cz/inventario/schema/migrations/migrator"
)

// probeMigrationDir is the embedded migration directory plus one migration at
// version whose up body is up.
func probeMigrationDir(c *qt.C, version int64, up string) fstest.MapFS {
	c.Helper()
	dir, ok := newerReleaseFS(c, nil).(fstest.MapFS)
	c.Assert(ok, qt.IsTrue)
	dir[fmt.Sprintf("%d_retry_probe.up.sql", version)] = &fstest.MapFile{Data: []byte(up)}
	dir[fmt.Sprintf("%d_retry_probe.down.sql", version)] = &fstest.MapFile{Data: []byte("DROP TABLE IF EXISTS retry_probe;\n")}
	return dir
}

// revisionState returns the state schema_migrations records for version, and
// false when it records no row for it.
func revisionState(c *qt.C, db *sql.DB, version int64) (string, bool) {
	c.Helper()
	var state string
	err := db.QueryRowContext(context.Background(),
		`SELECT state FROM schema_migrations WHERE version = $1`, version).Scan(&state)
	if errors.Is(err, sql.ErrNoRows) {
		return "", false
	}
	c.Assert(err, qt.IsNil)
	return state, true
}

// sqlState returns the SQLSTATE of the PostgreSQL error in err's chain.
func sqlState(c *qt.C, err error) string {
	c.Helper()
	pgErr, ok := errors.AsType[*pgconn.PgError](err)
	c.Assert(ok, qt.IsTrue, qt.Commentf("no PostgreSQL error in %v", err))
	return pgErr.Code
}

// tableExists reports whether the database has a table named name.
func tableExists(c *qt.C, db *sql.DB, name string) bool {
	c.Helper()
	var exists bool
	err := db.QueryRowContext(context.Background(), `SELECT to_regclass($1) IS NOT NULL`, name).Scan(&exists)
	c.Assert(err, qt.IsNil)
	return exists
}

// A migration whose transaction fails on a transient conflict with another
// session, a lock it waited for too long here and a deadlock in #2416, rolls
// back and applies nothing. MigrateUp removes the revision row Ptah left for
// it, so the attempt fails with the generic status and the retry a deploy
// wrapper makes applies the same file, where it used to stop on a dirty row. A
// dry run before the retry reaches the retry's verdict.
func TestMigrateUp_RetriesAMigrationWhoseTransactionRolledBack(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	versions := embeddedVersions(c)
	embedMax := versions[len(versions)-1]
	dsn, db := releaseDatabase(c, "rolled_back", embedMax)
	version := embedMax + 100
	_, err := db.ExecContext(ctx, `CREATE TABLE retry_lock (id INTEGER PRIMARY KEY)`)
	c.Assert(err, qt.IsNil)
	dir := probeMigrationDir(c, version, "-- +ptah lock_timeout=200ms\n"+
		"CREATE TABLE retry_probe (id INTEGER PRIMARY KEY);\n"+
		"ALTER TABLE retry_lock ADD COLUMN note TEXT;\n")

	holder, err := db.BeginTx(ctx, nil)
	c.Assert(err, qt.IsNil)
	_, err = holder.ExecContext(ctx, `LOCK TABLE retry_lock IN ACCESS EXCLUSIVE MODE`)
	c.Assert(err, qt.IsNil)
	// The migration's lock_timeout is what ends the wait; the deadline only
	// keeps the test from hanging if it stopped doing so.
	runCtx, cancel := context.WithTimeout(ctx, 2*time.Minute)
	var logs bytes.Buffer
	err = migrator.New(dsn, dir).
		SetLogger(slog.New(slog.NewJSONHandler(&logs, nil))).
		MigrateUp(runCtx, migrator.Args{})
	cancel()
	c.Assert(holder.Rollback(), qt.IsNil)

	c.Assert(err, qt.ErrorMatches, `(?s).*lock timeout.*`)
	c.Assert(sqlState(c, err), qt.Equals, "55P03")
	c.Assert(err, qt.Not(qt.ErrorIs), migrator.ErrDirtyMigration)
	c.Assert(err, qt.Not(qt.ErrorIs), migrator.ErrMigrationHistoryMismatch)
	_, recorded := revisionState(c, db, version)
	c.Assert(recorded, qt.IsFalse)
	c.Assert(tableExists(c, db, "retry_probe"), qt.IsFalse)
	c.Assert(logs.String(), qt.Contains, fmt.Sprintf(`"level":"WARN","msg":"removed the revision row of a migration `+
		`whose transaction rolled back, so a retry applies it again","version":%d`, version))

	before := revisionRows(c, db)
	err = migrator.New(dsn, dir).MigrateUp(ctx, migrator.Args{DryRun: true})
	c.Assert(err, qt.IsNil)
	c.Assert(revisionRows(c, db), qt.DeepEquals, before)

	err = migrator.New(dsn, dir).MigrateUp(ctx, migrator.Args{})
	c.Assert(err, qt.IsNil)
	state, recorded := revisionState(c, db, version)
	c.Assert(recorded, qt.IsTrue)
	c.Assert(state, qt.Equals, "applied")
	c.Assert(tableExists(c, db, "retry_probe"), qt.IsTrue)
}

// A migration whose transaction fails on the data or on its own SQL rolls back
// too, but fails the same way on every attempt. Its row stays failed, so the
// retry a deploy wrapper makes stops on a dirty row, dry run included, and an
// operator reads the error instead of the wrapper rerunning the migration for
// its whole retry budget. A statement timeout counts as such a failure: the
// statement runs as long on the next attempt.
func TestMigrateUp_KeepsAMigrationThatFailsOnEveryAttemptDirty(t *testing.T) {
	tests := []struct {
		name     string
		setup    string
		up       string
		sqlState string
	}{
		{
			name:     "division by zero",
			up:       "CREATE TABLE retry_probe (id INTEGER PRIMARY KEY);\nSELECT 1/0;\n",
			sqlState: "22012",
		},
		{
			name:     "unique index over duplicate rows",
			setup:    "CREATE TABLE retry_dupes (id INTEGER); INSERT INTO retry_dupes VALUES (1), (1);",
			up:       "CREATE TABLE retry_probe (id INTEGER PRIMARY KEY);\nCREATE UNIQUE INDEX retry_dupes_id ON retry_dupes (id);\n",
			sqlState: "23505",
		},
		{
			name:     "statement timeout",
			up:       "-- +ptah statement_timeout=100ms\nCREATE TABLE retry_probe (id INTEGER PRIMARY KEY);\nSELECT pg_sleep(5);\n",
			sqlState: "57014",
		},
	}
	for i, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()
			versions := embeddedVersions(c)
			embedMax := versions[len(versions)-1]
			dsn, db := releaseDatabase(c, fmt.Sprintf("every_attempt_%d", i), embedMax)
			version := embedMax + 100
			if tt.setup != "" {
				_, err := db.ExecContext(ctx, tt.setup)
				c.Assert(err, qt.IsNil)
			}
			dir := probeMigrationDir(c, version, tt.up)

			err := migrator.New(dsn, dir).MigrateUp(ctx, migrator.Args{})

			c.Assert(sqlState(c, err), qt.Equals, tt.sqlState)
			c.Assert(err, qt.Not(qt.ErrorIs), migrator.ErrDirtyMigration)
			state, recorded := revisionState(c, db, version)
			c.Assert(recorded, qt.IsTrue)
			c.Assert(state, qt.Equals, "failed")
			c.Assert(tableExists(c, db, "retry_probe"), qt.IsFalse)

			before := revisionRows(c, db)
			for _, run := range bothRuns {
				c.Run(run.name, func(c *qt.C) {
					err := migrator.New(dsn, dir).MigrateUp(ctx, run.args)

					c.Assert(err, qt.ErrorIs, migrator.ErrDirtyMigration)
					c.Assert(revisionRows(c, db), qt.DeepEquals, before)
				})
			}
		})
	}
}

// A migration that runs without a transaction commits each statement on its
// own, so a failure can leave some of its changes behind, and the revision row
// is all that says how far it got. It stays dirty whichever statement failed,
// the first one included, whose row reads exactly like a rolled-back
// transaction's. The next run refuses it, dry run included, so a deploy
// wrapper stops for a human.
func TestMigrateUp_KeepsAFailedMigrationWithoutATransactionDirty(t *testing.T) {
	tests := []struct {
		name       string
		up         string
		leavesBody bool
	}{
		{
			name:       "first statement fails",
			up:         "-- +ptah no_transaction\nSELECT 1/0;\nCREATE TABLE retry_probe (id INTEGER PRIMARY KEY);\n",
			leavesBody: false,
		},
		{
			name:       "later statement fails",
			up:         "-- +ptah no_transaction\nCREATE TABLE retry_probe (id INTEGER PRIMARY KEY);\nSELECT 1/0;\n",
			leavesBody: true,
		},
		{
			name:       "atlas directive",
			up:         "-- atlas:txmode none\n\nSELECT 1/0;\nCREATE TABLE retry_probe (id INTEGER PRIMARY KEY);\n",
			leavesBody: false,
		},
	}
	for i, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()
			versions := embeddedVersions(c)
			embedMax := versions[len(versions)-1]
			dsn, db := releaseDatabase(c, fmt.Sprintf("no_transaction_%d", i), embedMax)
			version := embedMax + 100
			dir := probeMigrationDir(c, version, tt.up)

			err := migrator.New(dsn, dir).MigrateUp(ctx, migrator.Args{})

			c.Assert(err, qt.ErrorMatches, `(?s).*division by zero.*`)
			c.Assert(err, qt.Not(qt.ErrorIs), migrator.ErrDirtyMigration)
			state, recorded := revisionState(c, db, version)
			c.Assert(recorded, qt.IsTrue)
			c.Assert(state, qt.Equals, "failed")
			c.Assert(tableExists(c, db, "retry_probe"), qt.Equals, tt.leavesBody)

			before := revisionRows(c, db)
			for _, run := range bothRuns {
				c.Run(run.name, func(c *qt.C) {
					err := migrator.New(dsn, dir).MigrateUp(ctx, run.args)

					c.Assert(err, qt.ErrorIs, migrator.ErrDirtyMigration)
					c.Assert(revisionRows(c, db), qt.DeepEquals, before)
				})
			}
		})
	}
}

// A migration whose statements all ran and whose COMMIT failed, here on a
// deferred foreign key, keeps its row. A failed COMMIT names no statement, and
// in general it can leave the outcome unknown: the server may have committed
// before the answer was lost. So the next run refuses it, dry run included.
func TestMigrateUp_KeepsAMigrationWhoseCommitFailedDirty(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	versions := embeddedVersions(c)
	embedMax := versions[len(versions)-1]
	dsn, db := releaseDatabase(c, "commit_failed", embedMax)
	version := embedMax + 100
	dir := probeMigrationDir(c, version, "CREATE TABLE retry_parent (id INTEGER PRIMARY KEY);\n"+
		"CREATE TABLE retry_probe (parent_id INTEGER REFERENCES retry_parent (id) DEFERRABLE INITIALLY DEFERRED);\n"+
		"INSERT INTO retry_probe VALUES (1);\n")

	err := migrator.New(dsn, dir).MigrateUp(ctx, migrator.Args{})

	c.Assert(err, qt.ErrorMatches, `(?s).*violates foreign key constraint.*`)
	c.Assert(err, qt.Not(qt.ErrorIs), migrator.ErrDirtyMigration)
	state, recorded := revisionState(c, db, version)
	c.Assert(recorded, qt.IsTrue)
	c.Assert(state, qt.Equals, "failed")
	c.Assert(tableExists(c, db, "retry_probe"), qt.IsFalse)

	before := revisionRows(c, db)
	for _, run := range bothRuns {
		c.Run(run.name, func(c *qt.C) {
			err := migrator.New(dsn, dir).MigrateUp(ctx, run.args)

			c.Assert(err, qt.ErrorIs, migrator.ErrDirtyMigration)
			c.Assert(revisionRows(c, db), qt.DeepEquals, before)
		})
	}
}
