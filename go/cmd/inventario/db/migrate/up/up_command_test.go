package up_test

import (
	"bytes"
	"context"
	"database/sql"
	"fmt"
	"net/url"
	"os"
	"testing"

	qt "github.com/frankban/quicktest"
	_ "github.com/jackc/pgx/v5/stdlib" // PostgreSQL driver
	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/internal/command"
	"go.5x5.cz/inventario/cmd/inventario/db/bootstrap/apply"
	"go.5x5.cz/inventario/cmd/inventario/db/migrate/up"
	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/internal/pgtest"
)

// The deploy wrappers read the process exit status, so the status is checked
// where the command returns it: a database whose newest applied migration no
// longer matches its file makes `migrate up` exit with 4 on the real run and
// on the dry run.
func TestMigrateUp_ExitsWithFourOnAChangedMigration(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	dsn, db := freshDatabase(c, "up_exit_status")

	dbConfig := &shared.DatabaseConfig{DBDSN: dsn}
	username := mustUsername(c, dsn)
	err := runDBCommand(apply.New(dbConfig).Cmd(), dbConfig, dsn,
		"--username="+username, "--username-for-migrations="+username)
	c.Assert(err, qt.IsNil)
	err = runDBCommand(up.New(dbConfig).Cmd(), dbConfig, dsn)
	c.Assert(command.ExitCodeFor(err), qt.Equals, 0)

	_, err = db.ExecContext(ctx, `UPDATE schema_migrations
		SET checksum = (SELECT checksum FROM schema_migrations ORDER BY version LIMIT 1)
		WHERE version = (SELECT max(version) FROM schema_migrations)`)
	c.Assert(err, qt.IsNil)

	for _, args := range [][]string{nil, {"--dry-run"}} {
		c.Run(fmt.Sprintf("args=%v", args), func(c *qt.C) {
			err := runDBCommand(up.New(dbConfig).Cmd(), dbConfig, dsn, args...)

			c.Assert(err, qt.ErrorMatches, `(?s).*checksum.*`)
			c.Assert(command.ExitCodeFor(err), qt.Equals, up.ExitCodeMigrationHistoryMismatch)
		})
	}
}

// freshDatabase creates an empty database of its own on the pgtest server, so
// the test can rewrite the revision table without touching another test's
// schema.
func freshDatabase(c *qt.C, name string) (dsn string, db *sql.DB) {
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

	db, err = sql.Open("pgx", dsn)
	c.Assert(err, qt.IsNil)
	c.Cleanup(func() { _ = db.Close() })
	return dsn, db
}

func mustUsername(c *qt.C, dsn string) string {
	c.Helper()
	u, err := url.Parse(dsn)
	c.Assert(err, qt.IsNil)
	return u.User.Username()
}

// runDBCommand runs cmd the way the CLI does, with the database flags
// registered and the DSN passed as a flag, and returns the error Execute
// returns, which is what main turns into the exit status.
func runDBCommand(cmd *cobra.Command, dbConfig *shared.DatabaseConfig, dsn string, extra ...string) error {
	shared.RegisterLocalDatabaseFlags(cmd, dbConfig)
	var out bytes.Buffer
	cmd.SetOut(&out)
	cmd.SetErr(&out)
	cmd.SetArgs(append([]string{"--db-dsn=" + dsn}, extra...))
	return cmd.Execute()
}
