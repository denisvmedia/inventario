package main

import (
	"os"

	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/common/version"
	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/cmd/inventool/db"
)

// Execute adds all child commands to the root command and sets flags appropriately.
// This is called by main.main(). It only needs to happen once to the rootCmd.
func Execute(args ...string) {
	err := shared.ExecuteRoot(newRootCommand(args...))
	if err != nil {
		os.Exit(1) //revive:disable-line:deep-exit
	}
}

// newRootCommand builds the command tree with args as its arguments.
func newRootCommand(args ...string) *cobra.Command {
	var rootCmd = &cobra.Command{
		Use:   "inventool",
		Short: "Inventario Developer Tool",
		Long: `TODO: complete command docs

Use "inventool [command] --help" for detailed information about each command.`,
		Args: cobra.NoArgs, // Disallow unknown subcommands
		// The commands read their config sections while the tree is built;
		// this is where what they could not read stops the command.
		PersistentPreRunE: shared.RejectConfigErrors,
		RunE: func(cmd *cobra.Command, _ []string) error {
			return cmd.Help()
		},
	}

	rootCmd.SetArgs(args)
	rootCmd.AddCommand(version.New())
	rootCmd.AddCommand(db.New())
	// Defaults come from the environment; --help must not print secrets.
	shared.RedactSecretDefaults(rootCmd)
	return rootCmd
}
