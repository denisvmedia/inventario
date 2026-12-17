package main

// White-box: the package is main, so there is no external test package, and
// the check that stops a command on a config error is the PersistentPreRunE
// of the root command that newRootCommand builds.

import (
	"bytes"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/cmd/inventario/shared"
)

func useConfigFile(c *qt.C, content string) string {
	path := filepath.Join(c.TempDir(), "config.yaml")
	c.Assert(os.WriteFile(path, []byte(content), 0o600), qt.IsNil)
	restore := shared.GetConfigFile()
	c.Cleanup(func() { shared.SetConfigFile(restore) })
	shared.SetConfigFile(path)
	return path
}

// TestRootCommand_ConfigErrorStopsTheCommand runs a command that reads no
// config of its own: a value in the migrate section, which
// `inventool db migrations generate` reads, that cannot be parsed stops it.
func TestRootCommand_ConfigErrorStopsTheCommand(t *testing.T) {
	c := qt.New(t)
	shared.ResetConfigErrorsForTesting(c)
	path := useConfigFile(c, "migrate:\n  preview: maybe\n")

	cmd := newRootCommand("version")
	var out bytes.Buffer
	cmd.SetOut(&out)
	cmd.SetErr(&out)
	err := shared.ExecuteRoot(cmd)

	c.Assert(err, qt.ErrorMatches, "(?s).*"+regexp.QuoteMeta("config file "+path+": migrate.preview: line 2: cannot unmarshal !!str `maybe` into bool")+".*")
	c.Assert(out.String(), qt.Not(qt.Contains), "Usage:")
}

// TestRootCommand_HelpIgnoresConfigError pins that help still works with a
// broken config file.
func TestRootCommand_HelpIgnoresConfigError(t *testing.T) {
	for _, tc := range []struct {
		args []string
		want string
	}{
		{args: []string{"help", "db", "migrations", "generate"}, want: "--preview"},
		{args: []string{}, want: "Usage:"},
	} {
		t.Run(strings.Join(tc.args, " "), func(t *testing.T) {
			c := qt.New(t)
			shared.ResetConfigErrorsForTesting(c)
			useConfigFile(c, "migrate:\n  preview: maybe\n")

			cmd := newRootCommand(tc.args...)
			var out bytes.Buffer
			cmd.SetOut(&out)
			cmd.SetErr(&out)

			c.Assert(shared.ExecuteRoot(cmd), qt.IsNil)
			c.Assert(out.String(), qt.Contains, tc.want)
			c.Assert(shared.ConfigError(), qt.IsNotNil)
		})
	}
}

// TestExecuteRoot_EarlyFailureShowsConfigError pins that a command that fails
// before the config check runs reports the config error too.
func TestExecuteRoot_EarlyFailureShowsConfigError(t *testing.T) {
	for _, args := range [][]string{
		{"nonsense"},
		{"version", "--bogus"},
	} {
		t.Run(strings.Join(args, " "), func(t *testing.T) {
			c := qt.New(t)
			shared.ResetConfigErrorsForTesting(c)
			path := useConfigFile(c, "migrate:\n  preview: maybe\n")
			configErr := "config file " + path + ": migrate.preview: line 2: cannot unmarshal !!str `maybe` into bool"

			cmd := newRootCommand(args...)
			var out bytes.Buffer
			cmd.SetOut(&out)
			cmd.SetErr(&out)
			err := shared.ExecuteRoot(cmd)

			c.Assert(err, qt.ErrorMatches, "(?s)unknown .+"+regexp.QuoteMeta(configErr)+".*")
			c.Assert(out.String(), qt.Contains, configErr)
		})
	}
}
