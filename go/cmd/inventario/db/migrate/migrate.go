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
  2. Environment variable: INVENTARIO_DB_DSN
  3. Configuration file: the top-level db_dsn key

  PostgreSQL connection string format:
    postgres://user:password@host:port/database?sslmode=disable

MIGRATION SAFETY:

  • Each migration runs in its own transaction
  • Failed migrations are automatically rolled back
  • Migration state is tracked in schema_migrations table
  • Always backup your database before running migrations in production

ROLLING BACK:

  There is no down command. In production, fix forward or go back to the
  previous release. "migrate up" accepts a database a newer release
  migrated: when every migration of its own is applied and the ones it does
  not have are all newer, it logs a warning and applies nothing. Going back
  to this release from the next one works even after that release's
  migrations ran, because each release's migrations must keep working with
  the previous release's code (expand-contract, Appendix C of PRODUCTION.md).
  A migration of the newer release that stopped partway is still refused as
  dirty, with exit status 3.

  That covers the previous release only. "migrate up" accepts a database two
  or more releases ahead just the same, since it cannot tell them apart, and
  going back that far needs the backup taken before the first upgrade you
  are reversing restored first. So does going back from a release whose migrations the previous
  release cannot run against, or that writes values the previous release
  does not know; such a release says so in the "### Operators" part of its
  CHANGELOG.md section. Read those notes before going back without a
  restore.

  v0.3.0 and earlier refuse a database that records a migration they have
  no file for. Going back to one of them after a migration added since that
  release ran, fully or in part, needs the backup taken before the first
  upgrade you are reversing restored first; an upgrade refused before any
  migration ran needs no restore. Appendix D of PRODUCTION.md shows how to tell the two apart, and
  how to run down migrations on a development database with the Ptah CLI.`,
		Args:        cobra.NoArgs, // Disallow unknown subcommands
		Annotations: map[string]string{shared.HelpOnlyAnnotation: "true"},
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
