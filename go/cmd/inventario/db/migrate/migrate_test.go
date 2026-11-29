package migrate_test

import (
	"bytes"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/cmd/inventario/db/migrate"
	"go.5x5.cz/inventario/cmd/inventario/shared"
)

func runMigrate(args ...string) (string, error) {
	var out bytes.Buffer
	cmd := migrate.New(&shared.DatabaseConfig{DBDSN: "memory://"})
	cmd.SetOut(&out)
	cmd.SetErr(&out)
	cmd.SetArgs(args)
	err := cmd.Execute()
	return out.String(), err
}

// The binary runs no down migrations. A script or an operator that asks for
// one gets an error, not the help text and a zero exit status.
func TestMigrate_RefusesDown(t *testing.T) {
	c := qt.New(t)

	_, err := runMigrate("down", "5")

	c.Assert(err, qt.ErrorMatches, `unknown command "down" for "migrate"`)
}

func TestMigrate_HelpSaysHowToRollBack(t *testing.T) {
	c := qt.New(t)

	out, err := runMigrate()

	c.Assert(err, qt.IsNil)
	c.Assert(out, qt.Contains, "There is no down command.")
}
