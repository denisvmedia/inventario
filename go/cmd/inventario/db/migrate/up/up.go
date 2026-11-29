package up

import (
	"context"
	"errors"
	"fmt"

	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/internal/command"
	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/schema/migrations/migrator"
)

// The exit statuses of a refusal a retry cannot change. They are distinct from
// the generic failure status so a retry wrapper can stop instead of exhausting
// its budget on a decided outcome, and distinct from each other because they
// need different fixes.
const (
	// ExitCodeDirtyMigration is returned when a previous attempt left a
	// migration recorded as dirty: one that stopped partway, or one whose
	// transaction rolled back on an error a retry repeats.
	ExitCodeDirtyMigration = 3
	// ExitCodeMigrationHistoryMismatch is returned when the database's
	// migration history does not match this binary's migrations.
	ExitCodeMigrationHistoryMismatch = 4
)

type Command struct {
	command.Base

	config Config
}

func New(dbConfig *shared.DatabaseConfig) *Command {
	c := &Command{}

	c.Base = command.NewBase(&cobra.Command{
		Use:   "up",
		Short: "Apply all pending migrations",
		Long: `Apply all pending database migrations to bring the schema up to date.

Each migration runs in its own transaction, so if any migration fails,
it will be rolled back and the migration process will stop. Its revision
row stays, recorded as dirty, so the next run refuses it until an
operator has looked. The exception is a statement that failed on a
conflict with another session (a deadlock, a serialization failure, or
the migration's lock_timeout): the revision row is removed as well, so
the next run applies the migration again. A migration whose file starts
with "-- +ptah no_transaction" or "-- atlas:txmode none" runs without a
transaction and always stays dirty when it fails.

A database a newer release migrated is left as it is: when every migration
of this binary is applied and the ones it does not have are all newer, up
logs a warning, applies nothing and succeeds. See ROLLING BACK in
"inventario db migrate --help".

A dry run makes the checks the real run makes before it applies anything,
and refuses what they refuse. It writes nothing, the revision table
included, and logs the statements it would run.

Exit status:
  0  Every migration of this binary is applied, or a newer release
     migrated the database (see above).
  1  Any other failure, such as an unreachable database, a migration
     lock held too long, or a migration that failed (see above). A retry
     can succeed, or it stops with 3.
  3  A migration is recorded as dirty: an earlier attempt failed in it
     and left its row, such as a migration whose transaction rolled back
     on an error a retry repeats, a migration without a transaction that
     stopped partway, a failed commit, or a killed process. Fix the cause,
     reconcile the schema and the revision row by hand, and run again.
  4  The database's migration history does not match this binary's
     migrations: it records newer migrations but lacks one of this
     binary's, an applied migration's file changed, an applied migration
     older than this binary's newest has no file here, or a pending
     migration is older than the newest applied one. The error names the
     migration.
  A retry of 3 or 4 gets the same answer, so a deploy wrapper stops on them.

Examples:
  inventario db migrate up                 # Apply all pending migrations
  inventario db migrate up --dry-run       # Preview what would be applied`,
		RunE: func(cmd *cobra.Command, args []string) error {
			return c.migrateUp(&c.config, dbConfig)
		},
	})

	c.registerFlags()

	return c
}

func (c *Command) registerFlags() {
	shared.TryReadSection("migrate", &c.config)
	shared.RegisterDryRunFlag(c.Cmd(), &c.config.DryRun)
	c.Cmd().Flags().StringVar(&c.config.MigrationsDir, "migrations-dir", c.config.MigrationsDir, "Directory containing migration files")
	c.Cmd().Flags().Lookup("migrations-dir").Hidden = true
}

// migrateUp handles the migrate up subcommand
func (c *Command) migrateUp(cfg *Config, dbConfig *shared.DatabaseConfig) error {
	dryRun := cfg.DryRun
	dsn := dbConfig.DBDSN

	migr := migrator.NewWithFallback(dsn, c.config.MigrationsDir)

	fmt.Println("=== MIGRATE UP ===")
	fmt.Printf("Database: %s\n", shared.RedactDSN(dsn))
	fmt.Println()

	migratorArgs := migrator.Args{
		DryRun: dryRun,
	}
	return WithRefusalExitCode(migr.MigrateUp(context.Background(), migratorArgs))
}

// WithRefusalExitCode gives an error of MigrateUp the exit status a retry
// wrapper branches on. Deploy wrappers retry `migrate up` because most
// failures are transient, such as an unreachable database or a lock held by a
// concurrent rollout. A dirty revision (#2416) and a history this binary
// cannot account for are decided, and retrying them only delays the point at
// which someone reads the logs. Any other error keeps the generic status.
func WithRefusalExitCode(err error) error {
	switch {
	case errors.Is(err, migrator.ErrDirtyMigration):
		return command.WithExitCode(err, ExitCodeDirtyMigration)
	case errors.Is(err, migrator.ErrMigrationHistoryMismatch):
		return command.WithExitCode(err, ExitCodeMigrationHistoryMismatch)
	default:
		return err
	}
}
