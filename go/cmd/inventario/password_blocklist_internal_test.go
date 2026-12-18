package main

// White-box: the package is main, so there is no external test package; the
// test walks the command tree that newRootCommand builds.

import (
	"slices"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/inventario/shared"
)

// Every command that sets a password, and only those, takes the file of
// extra refused passwords: a command without it would accept them.
func TestRootCommand_PasswordBlocklistFlagIsOnTheCommandsThatSetPasswords(t *testing.T) {
	c := qt.New(t)
	shared.ResetConfigErrorsForTesting(c)

	var got []string
	var walk func(cmd *cobra.Command)
	walk = func(cmd *cobra.Command) {
		if cmd.Flags().Lookup(shared.PasswordBlocklistFlag) != nil {
			got = append(got, cmd.CommandPath())
		}
		for _, sub := range cmd.Commands() {
			walk(sub)
		}
	}
	walk(newRootCommand())
	slices.Sort(got)

	c.Assert(got, qt.DeepEquals, []string{
		"inventario backoffice bootstrap",
		"inventario db migrate data",
		"inventario run",
		"inventario run all",
		"inventario run apiserver",
		"inventario users create",
		"inventario users update",
	})
}
