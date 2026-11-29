package migrate

import (
	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/inventario/db/migrate/data"
	"go.5x5.cz/inventario/cmd/inventario/db/migrate/list"
	"go.5x5.cz/inventario/cmd/inventario/db/migrate/up"
	"go.5x5.cz/inventario/cmd/inventario/db/migrate/verify"
	"go.5x5.cz/inventario/cmd/inventario/shared"
)

// New creates the migrate command group
func New(dbConfig *shared.DatabaseConfig) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "migrate",
		Short: "PostgreSQL database migration management",
		Long: `Advanced PostgreSQL database migration management using Ptah.

This command provides comprehensive PostgreSQL migration capabilities including:
- Apply pending migrations (up)
- List available migration files (list)
- Setup initial dataset with tenant/user structure (data)
- Check that the schema is up to date with this binary (verify)
- Dry run mode for safe testing

All migrations are embedded in the binary and support PostgreSQL-specific features
like triggers, functions, JSONB operators, and advanced indexing.

IMPORTANT: This migration system ONLY supports PostgreSQL databases.
Other database types are no longer supported in this version.

USAGE EXAMPLES:

  Apply all pending migrations:
    inventario db migrate up

  List available migration files:
    inventario db migrate list

  Check that the schema is up to date with this binary:
    inventario db migrate verify

  Preview migrations without applying:
    inventario db migrate up --dry-run

  Setup initial dataset with tenant/user structure:
    inventario db migrate data --dry-run

CONFIGURATION:

  The command reads database configuration from:
  1. Command line flag: --db-dsn
  2. Environment variable: DB_DSN
  3. Configuration file: db-dsn setting

  PostgreSQL connection string format:
    postgres://user:password@host:port/database?sslmode=disable

MIGRATION SAFETY:

  • Each migration runs in its own transaction
  • Failed migrations are automatically rolled back
  • Migration state is tracked in schema_migrations table
  • Always backup your database before running migrations in production

ROLLING BACK:

  There is no down command. In production, fix forward or go back to the
  previous release. An older release refuses a database that records a
  migration it has no file for, so once a migration of the newer release
  has run, fully or in part, going back needs the backup taken before the
  upgrade restored first. An upgrade refused before any migration ran needs
  no restore. Appendix D of PRODUCTION.md shows how to tell the two apart,
  and how to run down migrations on a development database with the Ptah
  CLI.`,
		Args: cobra.NoArgs, // Disallow unknown subcommands
		RunE: func(cmd *cobra.Command, _ []string) error {
			return cmd.Help()
		},
	}

	// Add subcommands
	cmd.AddCommand(up.New(dbConfig).Cmd())
	cmd.AddCommand(list.New(dbConfig).Cmd())
	cmd.AddCommand(data.New(dbConfig).Cmd())
	cmd.AddCommand(verify.New(dbConfig).Cmd())

	return cmd
}
