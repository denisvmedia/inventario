package db

import (
	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/inventario/db/bootstrap"
	"go.5x5.cz/inventario/cmd/inventario/db/drop"
	"go.5x5.cz/inventario/cmd/inventario/db/migrate"
	"go.5x5.cz/inventario/cmd/inventario/db/reset"
	"go.5x5.cz/inventario/cmd/inventario/db/status"
	"go.5x5.cz/inventario/cmd/inventario/shared"
)

// New creates the main db command.
func New() *cobra.Command {
	var cfg shared.DatabaseConfig

	var cmd = &cobra.Command{
		Use:   "db",
		Short: "Database management commands",
		Long: `Database management commands for PostgreSQL operations.

This command provides database management capabilities including:
- Bootstrap migrations for initial setup
- Schema migrations using Ptah
- Database maintenance operations

IMPORTANT: These commands ONLY support PostgreSQL databases.
Other database types are no longer supported in this version.`,
		Args:        cobra.NoArgs, // Disallow unknown subcommands
		Annotations: map[string]string{shared.HelpOnlyAnnotation: "true"},
		RunE: func(cmd *cobra.Command, _ []string) error {
			return cmd.Help()
		},
	}

	shared.RegisterDatabaseFlags(cmd, &cfg)

	// Add subcommands
	cmd.AddCommand(bootstrap.New(&cfg))
	cmd.AddCommand(migrate.New(&cfg))
	cmd.AddCommand(drop.New(&cfg).Cmd())
	cmd.AddCommand(reset.New(&cfg).Cmd())
	cmd.AddCommand(status.New(&cfg).Cmd())

	return cmd
}
