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
// config of its own: a value that cannot be parsed anywhere in the file stops
// it, with the key in the message and without the usage text.
func TestRootCommand_ConfigErrorStopsTheCommand(t *testing.T) {
	c := qt.New(t)
	shared.ResetConfigErrorsForTesting(c)
	path := useConfigFile(c, "run:\n  smtp_port: abc\n")

	cmd := newRootCommand("version")
	var out bytes.Buffer
	cmd.SetOut(&out)
	cmd.SetErr(&out)
	err := shared.ExecuteRoot(cmd)

	c.Assert(err, qt.ErrorMatches, "(?s).*"+regexp.QuoteMeta("config file "+path+": run.smtp_port: line 2: cannot unmarshal !!str `abc` into int")+".*")
	c.Assert(out.String(), qt.Not(qt.Contains), "Usage:")
}

// TestRootCommand_HelpIgnoresConfigError pins that help and shell completion
// still work with a broken config file, so the operator can look up the
// setting to fix.
func TestRootCommand_HelpIgnoresConfigError(t *testing.T) {
	for _, tc := range []struct {
		args []string
		want string
	}{
		{args: []string{"run", "--help"}, want: "--smtp-port"},
		{args: []string{"help", "run"}, want: "--smtp-port"},
		{args: []string{}, want: "Usage:"},
		{args: []string{"db"}, want: "Usage:"},
		{args: []string{"db", "migrate"}, want: "Usage:"},
		{args: []string{"completion", "bash"}, want: "bash completion"},
		{args: []string{"__complete", "ru"}, want: "run"},
	} {
		t.Run(strings.Join(tc.args, " "), func(t *testing.T) {
			c := qt.New(t)
			shared.ResetConfigErrorsForTesting(c)
			useConfigFile(c, "run:\n  smtp_port: abc\n")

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
// before the config check runs, on an unknown command, a missing argument or
// a flag that does not parse, reports the config error too.
func TestExecuteRoot_EarlyFailureShowsConfigError(t *testing.T) {
	for _, tc := range []struct {
		args []string
		want string
	}{
		{args: []string{"nonsense"}, want: `unknown command "nonsense" for "inventario"`},
		{args: []string{"db", "nonsense"}, want: `unknown command "nonsense" for "inventario db"`},
		{args: []string{"db", "migrate", "nonsense"}, want: `unknown command "nonsense" for "inventario db migrate"`},
		{args: []string{"users", "get"}, want: "accepts 1 arg(s), received 0"},
		{args: []string{"version", "--bogus"}, want: "unknown flag: --bogus"},
	} {
		t.Run(strings.Join(tc.args, " "), func(t *testing.T) {
			c := qt.New(t)
			shared.ResetConfigErrorsForTesting(c)
			path := useConfigFile(c, "run:\n  smtp_port: abc\n")
			configErr := "config file " + path + ": run.smtp_port: line 2: cannot unmarshal !!str `abc` into int"

			cmd := newRootCommand(tc.args...)
			var out bytes.Buffer
			cmd.SetOut(&out)
			cmd.SetErr(&out)
			err := shared.ExecuteRoot(cmd)

			c.Assert(err, qt.ErrorMatches, "(?s)"+regexp.QuoteMeta(tc.want)+".*"+regexp.QuoteMeta(configErr)+".*")
			c.Assert(out.String(), qt.Contains, configErr)
		})
	}
}
