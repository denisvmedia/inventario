package migrator_test

import (
	"bytes"
	"context"
	"database/sql"
	"fmt"
	"io/fs"
	"log/slog"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"

	qt "github.com/frankban/quicktest"
	ptahmigrator "ptah.run/migration/migrator"

	"go.5x5.cz/inventario/schema/migrations"
	"go.5x5.cz/inventario/schema/migrations/migrator"
)

// newerReleaseFS is the embedded migration directory plus the migrations the
// newer release in these tests adds, at the versions in newer.
func newerReleaseFS(c *qt.C, newer []int64) fs.FS {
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
	for _, version := range newer {
		dir[fmt.Sprintf("%d_add_newer_release_table.up.sql", version)] = &fstest.MapFile{
			Data: fmt.Appendf(nil, "CREATE TABLE newer_release_table_%d (id INTEGER PRIMARY KEY);\n", version),
		}
		dir[fmt.Sprintf("%d_add_newer_release_table.down.sql", version)] = &fstest.MapFile{
			Data: fmt.Appendf(nil, "DROP TABLE newer_release_table_%d;\n", version),
		}
	}
	return dir
}

// newerReleaseDatabase creates a database that the release after this binary
// migrated: every embedded migration is applied, and so are count migrations
// newer than all of them, by MigrateUp of the newer release's directory. It
// returns the database's DSN, a connection to it, this binary's newest
// migration and the newer release's ones. The database is dropped when the
// test ends.
func newerReleaseDatabase(c *qt.C, name string, count int) (dsn string, db *sql.DB, embedMax int64, newer []int64) {
	c.Helper()
	embedded, err := migrations.EmbeddedMigrationsFS()
	c.Assert(err, qt.IsNil)
	embedMax, err = migrations.MaxVersion(embedded)
	c.Assert(err, qt.IsNil)

	dsn, db = releaseDatabase(c, name, embedMax)
	for i := range count {
		newer = append(newer, embedMax+100*int64(i+1))
	}
	err = migrator.New(dsn, newerReleaseFS(c, newer)).MigrateUp(context.Background(), migrator.Args{})
	c.Assert(err, qt.IsNil)
	return dsn, db, embedMax, newer
}

// listVersions lists migration versions the way MigrateUp's messages do.
func listVersions(versions []int64) string {
	parts := make([]string, len(versions))
	for i, version := range versions {
		parts[i] = strconv.FormatInt(version, 10)
	}
	return strings.Join(parts, ", ")
}

// newerSchemaWarning is the warning MigrateUp logs, as slog's JSON handler
// writes it, for a database that records newer, the migrations of a newer
// release, past this binary's newest migration embedMax.
func newerSchemaWarning(embedMax int64, newer []int64) string {
	return fmt.Sprintf(`"level":"WARN","msg":"schema_migrations records migrations newer than the binary's embedded migrations: `+
		`a newer release migrated this database. Every migration of this binary is applied, so nothing is applied, `+
		`and this release runs on the newer schema","newer_versions":%q,"embedded_max_version":%d`,
		listVersions(newer), embedMax)
}

// bothRuns are a dry run and a real run of MigrateUp. A test that refuses a
// database runs both: the dry run reaches the real run's verdict, and neither
// writes anything.
var bothRuns = []struct {
	name string
	args migrator.Args
}{
	{name: "dry run", args: migrator.Args{DryRun: true}},
	{name: "real run", args: migrator.Args{}},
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
// each of its own migrations applied, and one or more it does not have, all
// newer than its own. Its MigrateUp, dry run included, warns and applies
// nothing, and succeeds, so the rollback's `migrate up` does not stop the
// deploy.
func TestMigrateUp_AcceptsADatabaseANewerReleaseMigrated(t *testing.T) {
	tests := []struct {
		name  string
		count int
	}{
		{name: "one newer migration", count: 1},
		{name: "two newer migrations", count: 2},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()
			dsn, db, embedMax, newer := newerReleaseDatabase(c, fmt.Sprintf("newer_release_%d", tt.count), tt.count)
			before := revisionRows(c, db)

			for _, run := range bothRuns {
				c.Run(run.name, func(c *qt.C) {
					var logs bytes.Buffer
					err := migrator.NewWithFallback(dsn, "").
						SetLogger(slog.New(slog.NewJSONHandler(&logs, nil))).
						MigrateUp(ctx, run.args)

					c.Assert(err, qt.IsNil)
					c.Assert(logs.String(), qt.Contains, newerSchemaWarning(embedMax, newer))
					c.Assert(revisionRows(c, db), qt.DeepEquals, before)
				})
			}
		})
	}
}

// The database records a migration newer than this binary's, and lacks one of
// this binary's own: its newest (the database is behind on this binary's
// migrations) or an older one (a gap). No release leaves that history, so
// MigrateUp refuses it, dry run included, and applies nothing.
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
			dsn, db, _, newer := newerReleaseDatabase(c, "newer_"+tt.name, 1)
			_, err := db.ExecContext(ctx, `DELETE FROM schema_migrations WHERE version = $1`, tt.missing)
			c.Assert(err, qt.IsNil)
			before := revisionRows(c, db)

			for _, run := range bothRuns {
				c.Run(run.name, func(c *qt.C) {
					err := migrator.NewWithFallback(dsn, "").MigrateUp(ctx, run.args)

					c.Assert(err, qt.ErrorIs, migrator.ErrMigrationGap)
					c.Assert(err, qt.ErrorIs, migrator.ErrMigrationHistoryMismatch)
					c.Assert(err, qt.ErrorMatches, fmt.Sprintf(
						`migration %d of this binary is not applied, yet the database records newer migrations this binary does not have \(%s\)\..*`,
						tt.missing, listVersions(newer)))
					c.Assert(revisionRows(c, db), qt.DeepEquals, before)
				})
			}
		})
	}
}

// A gap among this binary's migrations, with nothing newer recorded, is
// refused as before, dry run included: Ptah will not apply a migration older
// than the newest one applied.
func TestMigrateUp_RefusesAGapWithoutNewerMigrations(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	versions := embeddedVersions(c)
	dsn, db := releaseDatabase(c, "gap_only", versions[len(versions)-1])
	_, err := db.ExecContext(ctx, `DELETE FROM schema_migrations WHERE version = $1`, versions[len(versions)-2])
	c.Assert(err, qt.IsNil)
	before := revisionRows(c, db)

	for _, run := range bothRuns {
		c.Run(run.name, func(c *qt.C) {
			err := migrator.NewWithFallback(dsn, "").MigrateUp(ctx, run.args)

			var outOfOrder *ptahmigrator.OutOfOrderError
			c.Assert(err, qt.ErrorAs, &outOfOrder)
			c.Assert(err, qt.ErrorIs, migrator.ErrMigrationHistoryMismatch)
			c.Assert(revisionRows(c, db), qt.DeepEquals, before)
		})
	}
}

// A migration of the newer release that failed or stopped partway leaves its
// revision unfinished. Rolling back over it is refused as dirty, dry run
// included, as on any database: nobody can tell what the schema holds.
func TestMigrateUp_RefusesANewerDatabaseWithAnUnfinishedMigration(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	dsn, db, _, newer := newerReleaseDatabase(c, "newer_unfinished", 1)
	_, err := db.ExecContext(ctx, `UPDATE schema_migrations SET state = 'failed' WHERE version = $1`, newer[0])
	c.Assert(err, qt.IsNil)
	before := revisionRows(c, db)

	for _, run := range bothRuns {
		c.Run(run.name, func(c *qt.C) {
			err := migrator.NewWithFallback(dsn, "").MigrateUp(ctx, run.args)

			c.Assert(err, qt.ErrorIs, migrator.ErrDirtyMigration)
			c.Assert(err, qt.Not(qt.ErrorIs), migrator.ErrMigrationHistoryMismatch)
			c.Assert(revisionRows(c, db), qt.DeepEquals, before)
		})
	}
}

// The newer release accepted is one whose history contains this binary's
// migrations unchanged. A migration both share whose recorded checksum no
// longer matches this binary's file is refused, dry run included, as on any
// database.
func TestMigrateUp_RefusesANewerDatabaseWithAChangedMigration(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	versions := embeddedVersions(c)
	dsn, db, _, _ := newerReleaseDatabase(c, "newer_changed", 1)
	_, err := db.ExecContext(ctx,
		`UPDATE schema_migrations SET checksum = (SELECT checksum FROM schema_migrations WHERE version = $1) WHERE version = $2`,
		versions[0], versions[len(versions)-1])
	c.Assert(err, qt.IsNil)
	before := revisionRows(c, db)

	for _, run := range bothRuns {
		c.Run(run.name, func(c *qt.C) {
			err := migrator.NewWithFallback(dsn, "").MigrateUp(ctx, run.args)

			var mismatch *ptahmigrator.ChecksumMismatchError
			c.Assert(err, qt.ErrorAs, &mismatch)
			c.Assert(mismatch.Version, qt.Equals, versions[len(versions)-1])
			c.Assert(err, qt.ErrorIs, migrator.ErrMigrationHistoryMismatch)
			c.Assert(revisionRows(c, db), qt.DeepEquals, before)
		})
	}
}

// A changed migration on a database at this binary's own newest migration is
// refused by Ptah's apply rather than by the check of a newer database, and is
// classified the same way, dry run included.
func TestMigrateUp_RefusesAChangedMigration(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	versions := embeddedVersions(c)
	dsn, db := releaseDatabase(c, "changed_only", versions[len(versions)-1])
	_, err := db.ExecContext(ctx,
		`UPDATE schema_migrations SET checksum = (SELECT checksum FROM schema_migrations WHERE version = $1) WHERE version = $2`,
		versions[0], versions[len(versions)-1])
	c.Assert(err, qt.IsNil)
	before := revisionRows(c, db)

	for _, run := range bothRuns {
		c.Run(run.name, func(c *qt.C) {
			err := migrator.NewWithFallback(dsn, "").MigrateUp(ctx, run.args)

			var mismatch *ptahmigrator.ChecksumMismatchError
			c.Assert(err, qt.ErrorAs, &mismatch)
			c.Assert(mismatch.Version, qt.Equals, versions[len(versions)-1])
			c.Assert(err, qt.ErrorIs, migrator.ErrMigrationHistoryMismatch)
			c.Assert(revisionRows(c, db), qt.DeepEquals, before)
		})
	}
}

// A migration this binary does not have, recorded among its own rather than
// after them, does not come from a newer release. Ptah refuses it, dry run
// included, for having no file here.
func TestMigrateUp_RefusesAnUnknownMigrationOlderThanThisBinary(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	dsn, db, embedMax, newer := newerReleaseDatabase(c, "unknown_older", 1)
	_, err := db.ExecContext(ctx, `UPDATE schema_migrations SET version = $1 WHERE version = $2`, embedMax-1, newer[0])
	c.Assert(err, qt.IsNil)
	before := revisionRows(c, db)

	for _, run := range bothRuns {
		c.Run(run.name, func(c *qt.C) {
			err := migrator.NewWithFallback(dsn, "").MigrateUp(ctx, run.args)

			var missing *ptahmigrator.MissingMigrationError
			c.Assert(err, qt.ErrorAs, &missing)
			c.Assert(missing.Version, qt.Equals, embedMax-1)
			c.Assert(err, qt.ErrorIs, migrator.ErrMigrationHistoryMismatch)
			c.Assert(revisionRows(c, db), qt.DeepEquals, before)
		})
	}
}

// A migration whose body fails, a deadlock against a concurrent ALTER TABLE
// for example, is not a refusal of the history: the attempt that hits it is
// neither dirty nor a history this binary cannot account for, so it keeps the
// generic exit status.
func TestMigrateUp_AFailingMigrationIsNotARefusalOfTheHistory(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	versions := embeddedVersions(c)
	embedMax := versions[len(versions)-1]
	dsn, _ := releaseDatabase(c, "failing_body", embedMax)
	dir, ok := newerReleaseFS(c, nil).(fstest.MapFS)
	c.Assert(ok, qt.IsTrue)
	dir[fmt.Sprintf("%d_fails.up.sql", embedMax+100)] = &fstest.MapFile{Data: []byte("SELECT 1/0;\n")}
	dir[fmt.Sprintf("%d_fails.down.sql", embedMax+100)] = &fstest.MapFile{Data: []byte("SELECT 1;\n")}

	err := migrator.New(dsn, dir).MigrateUp(ctx, migrator.Args{})

	c.Assert(err, qt.ErrorMatches, `(?s).*division by zero.*`)
	c.Assert(err, qt.Not(qt.ErrorIs), migrator.ErrMigrationHistoryMismatch)
	c.Assert(err, qt.Not(qt.ErrorIs), migrator.ErrDirtyMigration)
}
