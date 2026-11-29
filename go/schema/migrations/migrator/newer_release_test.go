package migrator_test

import (
	"bytes"
	"context"
	"database/sql"
	"fmt"
	"io/fs"
	"log/slog"
	"strings"
	"testing"
	"testing/fstest"

	qt "github.com/frankban/quicktest"
	ptahmigrator "ptah.run/migration/migrator"

	"go.5x5.cz/inventario/schema/migrations"
	"go.5x5.cz/inventario/schema/migrations/migrator"
)

// newerReleaseFS is the embedded migration directory plus the one migration
// the newer release in these tests adds, at version newer.
func newerReleaseFS(c *qt.C, newer int64) fs.FS {
	c.Helper()
	embedded, err := migrations.EmbeddedMigrationsFS()
	c.Assert(err, qt.IsNil)

	dir := fstest.MapFS{}
	entries, err := fs.ReadDir(embedded, ".")
	c.Assert(err, qt.IsNil)
	for _, entry := range entries {
		if !strings.HasSuffix(entry.Name(), ".sql") {
			continue
		}
		data, err := fs.ReadFile(embedded, entry.Name())
		c.Assert(err, qt.IsNil)
		dir[entry.Name()] = &fstest.MapFile{Data: data}
	}
	dir[fmt.Sprintf("%d_add_newer_release_table.up.sql", newer)] = &fstest.MapFile{
		Data: []byte("CREATE TABLE newer_release_table (id INTEGER PRIMARY KEY);\n"),
	}
	dir[fmt.Sprintf("%d_add_newer_release_table.down.sql", newer)] = &fstest.MapFile{
		Data: []byte("DROP TABLE newer_release_table;\n"),
	}
	return dir
}

// newerReleaseDatabase creates a database that the release after this binary
// migrated: every embedded migration is applied, and so is one migration
// newer than all of them, by MigrateUp of the newer release's directory. It
// returns the database's DSN, a connection to it, this binary's newest
// migration and the newer release's one. The database is dropped when the
// test ends.
func newerReleaseDatabase(c *qt.C, name string) (dsn string, db *sql.DB, embedMax, newer int64) {
	c.Helper()
	embedded, err := migrations.EmbeddedMigrationsFS()
	c.Assert(err, qt.IsNil)
	embedMax, err = migrations.MaxVersion(embedded)
	c.Assert(err, qt.IsNil)

	dsn, db = releaseDatabase(c, name, embedMax)
	newer = embedMax + 100
	err = migrator.New(dsn, newerReleaseFS(c, newer)).MigrateUp(context.Background(), migrator.Args{})
	c.Assert(err, qt.IsNil)
	return dsn, db, embedMax, newer
}

// revisionRows returns every row of schema_migrations, every column of each,
// in version order.
func revisionRows(c *qt.C, db *sql.DB) []string {
	c.Helper()
	rows, err := db.QueryContext(context.Background(),
		`SELECT row_to_json(r)::text FROM schema_migrations r ORDER BY version`)
	c.Assert(err, qt.IsNil)
	defer rows.Close()
	var out []string
	for rows.Next() {
		var row string
		c.Assert(rows.Scan(&row), qt.IsNil)
		out = append(out, row)
	}
	c.Assert(rows.Err(), qt.IsNil)
	return out
}

// embeddedVersions returns the versions of this binary's migrations, in
// ascending order.
func embeddedVersions(c *qt.C) []int64 {
	c.Helper()
	embedded, err := migrations.EmbeddedMigrationsFS()
	c.Assert(err, qt.IsNil)
	provider, err := ptahmigrator.NewFSMigrationProvider(embedded)
	c.Assert(err, qt.IsNil)
	var versions []int64
	for _, migration := range provider.Migrations() {
		versions = append(versions, migration.Version)
	}
	return versions
}

// A release rolled back over a database the release after it migrated finds
// each of its own migrations applied, and one it does not have that is newer
// than all of them. Its MigrateUp, dry run included, warns and applies
// nothing, and succeeds, so the rollback's `migrate up` does not stop the
// deploy.
func TestMigrateUp_AcceptsADatabaseANewerReleaseMigrated(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	dsn, db, embedMax, newer := newerReleaseDatabase(c, "newer_release")
	before := revisionRows(c, db)

	var logs bytes.Buffer
	err := migrator.NewWithFallback(dsn, "").
		SetLogger(slog.New(slog.NewTextHandler(&logs, nil))).
		MigrateUp(ctx, migrator.Args{})
	c.Assert(err, qt.IsNil)
	c.Assert(logs.String(), qt.Contains,
		`level=WARN msg="schema_migrations records migrations newer than the binary's embedded migrations`)
	c.Assert(logs.String(), qt.Contains, fmt.Sprintf("newer_versions=%d embedded_max_version=%d", newer, embedMax))

	var dryRunLogs bytes.Buffer
	err = migrator.NewWithFallback(dsn, "").
		SetLogger(slog.New(slog.NewTextHandler(&dryRunLogs, nil))).
		MigrateUp(ctx, migrator.Args{DryRun: true})
	c.Assert(err, qt.IsNil)
	c.Assert(dryRunLogs.String(), qt.Contains, "level=WARN")

	c.Assert(revisionRows(c, db), qt.DeepEquals, before)
}

// The database records a migration newer than this binary's, and lacks one of
// this binary's own: its newest (the database is behind on this binary's
// migrations) or an older one (a gap). No release leaves that history, so
// MigrateUp refuses it and applies nothing.
func TestMigrateUp_RefusesANewerDatabaseThatLacksAMigrationOfThisBinary(t *testing.T) {
	versions := embeddedVersions(qt.New(t))
	tests := []struct {
		name    string
		missing int64
	}{
		{name: "behind", missing: versions[len(versions)-1]},
		{name: "gap", missing: versions[len(versions)-2]},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()
			dsn, db, _, newer := newerReleaseDatabase(c, "newer_"+tt.name)
			_, err := db.ExecContext(ctx, `DELETE FROM schema_migrations WHERE version = $1`, tt.missing)
			c.Assert(err, qt.IsNil)
			before := revisionRows(c, db)

			err = migrator.NewWithFallback(dsn, "").MigrateUp(ctx, migrator.Args{})

			c.Assert(err, qt.ErrorIs, migrator.ErrMigrationGap)
			c.Assert(err, qt.ErrorMatches, fmt.Sprintf(
				`migration %d of this binary is not applied, yet the database records newer migrations this binary does not have \(%d\)\..*`,
				tt.missing, newer))
			c.Assert(revisionRows(c, db), qt.DeepEquals, before)
		})
	}
}

// A gap among this binary's migrations, with nothing newer recorded, is
// refused as before: Ptah will not apply a migration older than the newest
// one applied.
func TestMigrateUp_RefusesAGapWithoutNewerMigrations(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	versions := embeddedVersions(c)
	dsn, db := releaseDatabase(c, "gap_only", versions[len(versions)-1])
	_, err := db.ExecContext(ctx, `DELETE FROM schema_migrations WHERE version = $1`, versions[len(versions)-2])
	c.Assert(err, qt.IsNil)
	before := revisionRows(c, db)

	err = migrator.NewWithFallback(dsn, "").MigrateUp(ctx, migrator.Args{})

	var outOfOrder *ptahmigrator.OutOfOrderError
	c.Assert(err, qt.ErrorAs, &outOfOrder)
	c.Assert(revisionRows(c, db), qt.DeepEquals, before)
}

// A migration of the newer release that failed or stopped partway leaves its
// revision unfinished. Rolling back over it is refused as dirty, as on any
// database: nobody can tell what the schema holds.
func TestMigrateUp_RefusesANewerDatabaseWithAnUnfinishedMigration(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	dsn, db, _, newer := newerReleaseDatabase(c, "newer_unfinished")
	_, err := db.ExecContext(ctx, `UPDATE schema_migrations SET state = 'failed' WHERE version = $1`, newer)
	c.Assert(err, qt.IsNil)
	before := revisionRows(c, db)

	err = migrator.NewWithFallback(dsn, "").MigrateUp(ctx, migrator.Args{})

	c.Assert(err, qt.ErrorIs, migrator.ErrDirtyMigration)
	c.Assert(revisionRows(c, db), qt.DeepEquals, before)
}

// The newer release accepted is one whose history contains this binary's
// migrations unchanged. A migration both share whose recorded checksum no
// longer matches this binary's file is refused, as on any database.
func TestMigrateUp_RefusesANewerDatabaseWithAChangedMigration(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	versions := embeddedVersions(c)
	dsn, db, _, _ := newerReleaseDatabase(c, "newer_changed")
	_, err := db.ExecContext(ctx,
		`UPDATE schema_migrations SET checksum = (SELECT checksum FROM schema_migrations WHERE version = $1) WHERE version = $2`,
		versions[0], versions[len(versions)-1])
	c.Assert(err, qt.IsNil)
	before := revisionRows(c, db)

	err = migrator.NewWithFallback(dsn, "").MigrateUp(ctx, migrator.Args{})

	var mismatch *ptahmigrator.ChecksumMismatchError
	c.Assert(err, qt.ErrorAs, &mismatch)
	c.Assert(mismatch.Version, qt.Equals, versions[len(versions)-1])
	c.Assert(revisionRows(c, db), qt.DeepEquals, before)
}

// A migration this binary does not have, recorded among its own rather than
// after them, does not come from a newer release. Ptah refuses it for having
// no file here.
func TestMigrateUp_RefusesAnUnknownMigrationOlderThanThisBinary(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	dsn, db, embedMax, newer := newerReleaseDatabase(c, "unknown_older")
	_, err := db.ExecContext(ctx, `UPDATE schema_migrations SET version = $1 WHERE version = $2`, embedMax-1, newer)
	c.Assert(err, qt.IsNil)
	before := revisionRows(c, db)

	err = migrator.NewWithFallback(dsn, "").MigrateUp(ctx, migrator.Args{})

	var missing *ptahmigrator.MissingMigrationError
	c.Assert(err, qt.ErrorAs, &missing)
	c.Assert(missing.Version, qt.Equals, embedMax-1)
	c.Assert(revisionRows(c, db), qt.DeepEquals, before)
}
