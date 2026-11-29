package migrator_test

import (
	"context"
	"database/sql"
	"fmt"
	"net/url"
	"os"
	"testing"

	qt "github.com/frankban/quicktest"
	_ "github.com/jackc/pgx/v5/stdlib"
	"ptah.run/dbschema"
	ptahmigrator "ptah.run/migration/migrator"

	"go.5x5.cz/inventario/internal/pgtest"
	"go.5x5.cz/inventario/schema/bootstrap"
	"go.5x5.cz/inventario/schema/migrations"
	"go.5x5.cz/inventario/schema/migrations/migrator"
)

const (
	// v022LastMigration is the newest migration v0.2.2 ships: a database it
	// left behind is migrated up to here.
	v022LastMigration = 1790430718
	// v030LastMigration is the newest migration v0.3.0 ships.
	v030LastMigration = 1795868813
)

// releaseDatabase creates a database with the schema the release whose newest
// migration is lastMigration leaves behind, and returns its DSN and a
// connection to it. The database holds one tenant ("t1"), user ("u1") and
// group ("g1") for files to belong to, and is dropped when the test ends.
func releaseDatabase(c *qt.C, name string, lastMigration int64) (dsn string, db *sql.DB) {
	c.Helper()
	ctx := context.Background()

	baseDSN := pgtest.DSN(c.TB)
	admin, err := sql.Open("pgx", baseDSN)
	c.Assert(err, qt.IsNil)
	c.Cleanup(func() { _ = admin.Close() })

	name = fmt.Sprintf("inventario_%s_%d", name, os.Getpid())
	_, err = admin.ExecContext(ctx, `DROP DATABASE IF EXISTS `+name+` WITH (FORCE)`)
	c.Assert(err, qt.IsNil)
	_, err = admin.ExecContext(ctx, `CREATE DATABASE `+name)
	c.Assert(err, qt.IsNil)
	c.Cleanup(func() {
		_, _ = admin.ExecContext(context.Background(), `DROP DATABASE IF EXISTS `+name+` WITH (FORCE)`)
	})

	u, err := url.Parse(baseDSN)
	c.Assert(err, qt.IsNil)
	u.Path = "/" + name
	dsn = u.String()

	username := u.User.Username()
	err = bootstrap.New().Apply(ctx, bootstrap.ApplyArgs{
		DSN: dsn,
		Template: bootstrap.TemplateData{
			Username:                    username,
			UsernameForMigrations:       username,
			UsernameForBackgroundWorker: username,
		},
	})
	c.Assert(err, qt.IsNil)

	migFS, err := migrations.EmbeddedMigrationsFS()
	c.Assert(err, qt.IsNil)
	conn, err := dbschema.ConnectToDatabase(ctx, dsn)
	c.Assert(err, qt.IsNil)
	defer conn.Close()
	release, err := ptahmigrator.NewFSMigrator(conn, migFS)
	c.Assert(err, qt.IsNil)
	err = release.MigrateUpWithOptions(ctx, ptahmigrator.MigrateUpOptions{TargetVersion: lastMigration})
	c.Assert(err, qt.IsNil)

	db, err = sql.Open("pgx", dsn)
	c.Assert(err, qt.IsNil)
	c.Cleanup(func() { _ = db.Close() })

	_, err = db.ExecContext(ctx, `INSERT INTO tenants (id, name, slug) VALUES ('t1', 'Acme', 'acme')`)
	c.Assert(err, qt.IsNil)
	_, err = db.ExecContext(ctx, `INSERT INTO users (id, tenant_id, email, password_hash, name)
		VALUES ('u1', 't1', 'owner@example.com', 'x', 'Owner')`)
	c.Assert(err, qt.IsNil)
	_, err = db.ExecContext(ctx, `INSERT INTO location_groups (id, tenant_id, slug, name, created_by)
		VALUES ('g1', 't1', 'home', 'Home', 'u1')`)
	c.Assert(err, qt.IsNil)

	return dsn, db
}

// insertLegacyFile stores a file of tenant t1, group g1 with the given values
// in its legacy link columns.
func insertLegacyFile(c *qt.C, db *sql.DB, id string, linkType, linkID, linkMeta any) {
	c.Helper()
	_, err := db.ExecContext(context.Background(), `
		INSERT INTO files (id, uuid, tenant_id, group_id, created_by_user_id, type, path, original_path, ext, mime_type,
			linked_entity_type, linked_entity_id, linked_entity_meta)
		VALUES ($1, $1, 't1', 'g1', 'u1', 'document', $1, 'files/' || $1, '.pdf', 'application/pdf', $2, $3, $4)`,
		id, linkType, linkID, linkMeta)
	c.Assert(err, qt.IsNil)
}

// hasLegacyFileLinkColumn reports whether files still has linked_entity_type.
func hasLegacyFileLinkColumn(c *qt.C, db *sql.DB) bool {
	c.Helper()
	var exists bool
	err := db.QueryRowContext(context.Background(), `
		SELECT EXISTS (
			SELECT 1 FROM information_schema.columns
			WHERE table_name = 'files' AND column_name = 'linked_entity_type'
		)`).Scan(&exists)
	c.Assert(err, qt.IsNil)
	return exists
}

// A v0.2.x database that skips v0.3.0 still has its file attachments in the
// legacy columns, which a pending migration drops. MigrateUp refuses it, the
// dry run included, before it applies anything.
func TestMigrateUp_StopsWhileFilesHaveLegacyLinks(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	dsn, db := releaseDatabase(c, "skipped_v030", v022LastMigration)
	insertLegacyFile(c, db, "receipt", "commodity", "tv", "invoices")
	insertLegacyFile(c, db, "plan", "location", "home", "files")
	// v0.3.0 empties a row with a type and no id too, so it counts; a row with
	// an id and no type is one v0.3.0 never touches, so it does not.
	insertLegacyFile(c, db, "type-only", "commodity", "", "")
	insertLegacyFile(c, db, "id-only", "", "tv", "")
	insertLegacyFile(c, db, "standalone", "", "", "")

	err := migrator.NewWithFallback(dsn, "").MigrateUp(ctx, migrator.Args{DryRun: true})
	c.Assert(err, qt.ErrorIs, migrator.ErrLegacyFileLinksNotMoved)

	err = migrator.NewWithFallback(dsn, "").MigrateUp(ctx, migrator.Args{})
	c.Assert(err, qt.ErrorIs, migrator.ErrLegacyFileLinksNotMoved)
	c.Assert(err, qt.ErrorMatches,
		`the legacy columns files.linked_entity_type and files.linked_entity_id still hold the attachments of 3 files, `+
			`and a pending migration drops them\. .*run v0\.3\.0 until `+
			"`SELECT count\\(\\*\\) FROM files WHERE COALESCE\\(linked_entity_type, ''\\) <> ''`"+
			` returns 0, then run the migrations again`)

	var version int64
	err = db.QueryRowContext(ctx, `SELECT MAX(version) FROM schema_migrations WHERE state = 'applied'`).Scan(&version)
	c.Assert(err, qt.IsNil)
	c.Assert(version, qt.Equals, int64(v022LastMigration), qt.Commentf("MigrateUp applied migrations it should have refused"))
	c.Assert(hasLegacyFileLinkColumn(c, db), qt.IsTrue)
}

// Once v0.3.0 has moved every attachment, the legacy columns hold only empty
// values, NULLs and ids without a type, and MigrateUp drops them.
func TestMigrateUp_DropsLegacyFileLinkColumnsOnceMoved(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	dsn, db := releaseDatabase(c, "moved_v030", v030LastMigration)
	insertLegacyFile(c, db, "moved", "", "", "")
	insertLegacyFile(c, db, "null", nil, nil, nil)
	insertLegacyFile(c, db, "id-only", "", "tv", "")

	err := migrator.NewWithFallback(dsn, "").MigrateUp(ctx, migrator.Args{})
	c.Assert(err, qt.IsNil)

	c.Assert(hasLegacyFileLinkColumn(c, db), qt.IsFalse)
	var files int
	err = db.QueryRowContext(ctx, `SELECT count(*) FROM files`).Scan(&files)
	c.Assert(err, qt.IsNil)
	c.Assert(files, qt.Equals, 3)
}

// loginRole creates a login role that is neither a superuser nor exempt from
// row security, and makes it a member of inventario_app: the shape of the
// application's login, with the table privileges bootstrap gives that role. It
// works in the database db is connected to, and returns dsn with the role's
// credentials. When the test ends the role is dropped with what it owns there.
func loginRole(c *qt.C, db *sql.DB, dsn, role string) string {
	c.Helper()
	ctx := context.Background()
	const password = "probe-password"

	_, _ = db.ExecContext(ctx, `DROP ROLE IF EXISTS `+role)
	_, err := db.ExecContext(ctx, `CREATE ROLE `+role+` LOGIN NOSUPERUSER NOBYPASSRLS PASSWORD '`+password+`'`)
	c.Assert(err, qt.IsNil)
	c.Cleanup(func() {
		ctx := context.Background()
		_, _ = db.ExecContext(ctx, `REASSIGN OWNED BY `+role+` TO CURRENT_USER`)
		_, _ = db.ExecContext(ctx, `DROP OWNED BY `+role)
		_, _ = db.ExecContext(ctx, `DROP ROLE IF EXISTS `+role)
	})

	_, err = db.ExecContext(ctx, `GRANT inventario_app TO `+role)
	c.Assert(err, qt.IsNil)
	return swapCredentials(c, dsn, role, password)
}

// Row security hides every files row from a role that does not own the table,
// such as an application DSN given to a dry run. The check fails for that
// role instead of counting zero and letting the drop through.
func TestMigrateUp_LegacyFileLinkCheckFailsForAFilteredRole(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	dsn, db := releaseDatabase(c, "legacy_links_filtered", v022LastMigration)
	insertLegacyFile(c, db, "receipt", "commodity", "tv", "invoices")
	readerDSN := loginRole(c, db, dsn, "inventario_legacy_links_reader")

	reader, err := sql.Open("pgx", readerDSN)
	c.Assert(err, qt.IsNil)
	c.Cleanup(func() { _ = reader.Close() })
	var seen int
	err = reader.QueryRowContext(ctx, `SELECT count(*) FROM files WHERE COALESCE(linked_entity_type, '') <> ''`).Scan(&seen)
	c.Assert(err, qt.IsNil)
	c.Assert(seen, qt.Equals, 0, qt.Commentf("row security does not hide the rows from the role; the test would pass vacuously"))

	err = migrator.NewWithFallback(readerDSN, "").MigrateUp(ctx, migrator.Args{DryRun: true})
	c.Assert(err, qt.Not(qt.ErrorIs), migrator.ErrLegacyFileLinksNotMoved)
	c.Assert(err, qt.ErrorMatches, `failed to count the files with a legacy link: .*row-level security.*`)
}

// In production the migration role owns files and is no superuser. Row
// security does not apply to a table's owner, so the check counts every row.
func TestMigrateUp_LegacyFileLinkCheckCountsForANonSuperuserOwner(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	dsn, db := releaseDatabase(c, "legacy_links_owner", v022LastMigration)
	insertLegacyFile(c, db, "receipt", "commodity", "tv", "invoices")
	ownerDSN := loginRole(c, db, dsn, "inventario_legacy_links_owner")
	_, err := db.ExecContext(ctx, `ALTER TABLE files OWNER TO inventario_legacy_links_owner`)
	c.Assert(err, qt.IsNil)

	err = migrator.NewWithFallback(ownerDSN, "").MigrateUp(ctx, migrator.Args{DryRun: true})
	c.Assert(err, qt.ErrorIs, migrator.ErrLegacyFileLinksNotMoved)
	c.Assert(err, qt.ErrorMatches, `.* still hold the attachments of 1 file, .*`)
}
