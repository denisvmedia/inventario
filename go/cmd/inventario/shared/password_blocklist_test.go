package shared_test

import (
	"io"
	"os"
	"path/filepath"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/internal/passwordblocklist"
)

// blocklistFile writes a blocklist file that refuses "Wombat-Quokka-7".
func blocklistFile(c *qt.C) string {
	path := filepath.Join(c.TempDir(), "blocklist.txt")
	c.Assert(os.WriteFile(path, []byte("wombat-quokka-7\n"), 0o600), qt.IsNil)
	return path
}

// passwordCommand is a command that sets passwords: it records whether the
// password "Wombat-Quokka-7" was refused when it ran, and the order in which
// its own PreRunE and RunE ran.
func passwordCommand(c *qt.C, args ...string) (cmd *cobra.Command, refused *bool, calls *[]string) {
	refused = new(false)
	calls = new([]string{})
	cmd = &cobra.Command{
		Use: "set-password",
		PreRunE: func(_ *cobra.Command, _ []string) error {
			*calls = append(*calls, "pre-run")
			return nil
		},
		RunE: func(_ *cobra.Command, _ []string) error {
			*calls = append(*calls, "run")
			*refused = passwordblocklist.Check("Wombat-Quokka-7", "", "") == passwordblocklist.Common
			return nil
		},
	}
	var cfg shared.PasswordBlocklistConfig
	shared.RegisterPasswordBlocklistFlags(cmd, &cfg)
	cmd.SetArgs(args)
	cmd.SetOut(io.Discard)
	cmd.SetErr(io.Discard)
	c.Cleanup(passwordblocklist.UnloadFile)
	return cmd, refused, calls
}

func TestRegisterPasswordBlocklistFlags_LoadsTheFileTheFlagNames(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, "")
	cmd, refused, calls := passwordCommand(c, "--password-blocklist-file="+blocklistFile(c))

	c.Assert(cmd.Execute(), qt.IsNil)
	c.Assert(*refused, qt.IsTrue)
	c.Assert(*calls, qt.DeepEquals, []string{"pre-run", "run"})
}

func TestRegisterPasswordBlocklistFlags_LoadsTheFileTheEnvironmentNames(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, "")
	c.Setenv("INVENTARIO_PASSWORD_BLOCKLIST_FILE", blocklistFile(c))
	cmd, refused, _ := passwordCommand(c)

	c.Assert(cmd.Execute(), qt.IsNil)
	c.Assert(*refused, qt.IsTrue)
}

func TestRegisterPasswordBlocklistFlags_LoadsTheFileTheConfigFileNames(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, "password_blocklist_file: "+blocklistFile(c)+"\n")
	cmd, refused, _ := passwordCommand(c)

	c.Assert(cmd.Execute(), qt.IsNil)
	c.Assert(*refused, qt.IsTrue)
}

func TestRegisterPasswordBlocklistFlags_WithoutTheSettingOnlyTheBuiltInListApplies(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, "")
	cmd, refused, _ := passwordCommand(c)

	c.Assert(cmd.Execute(), qt.IsNil)
	c.Assert(*refused, qt.IsFalse)
}

// A file that cannot be read stops the command before it runs: going on
// would accept the passwords the operator asked to refuse.
func TestRegisterPasswordBlocklistFlags_MissingFileStopsTheCommand(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, "")
	missing := filepath.Join(c.TempDir(), "missing.txt")
	cmd, _, calls := passwordCommand(c, "--password-blocklist-file="+missing)

	err := cmd.Execute()

	c.Assert(err, qt.ErrorMatches, `cannot read the password blocklist file \(--password-blocklist-file, INVENTARIO_PASSWORD_BLOCKLIST_FILE\): open .*missing\.txt: no such file or directory`)
	c.Assert(err, qt.ErrorIs, os.ErrNotExist)
	c.Assert(*calls, qt.DeepEquals, []string{"pre-run"})
}
