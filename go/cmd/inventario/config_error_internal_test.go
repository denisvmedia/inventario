package main

// White-box: the package is main, so there is no external test package, and
// the check that stops a command on a config error is the PersistentPreRunE
// of the root command that newRootCommand builds.

import (
	"bytes"
	"os"
	"path/filepath"
	"regexp"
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
	path := useConfigFile(c, "run:\n  smtp_port: abc\n")

	cmd := newRootCommand("version")
	var out bytes.Buffer
	cmd.SetOut(&out)
	cmd.SetErr(&out)
	err := cmd.Execute()

	c.Assert(err, qt.ErrorMatches, "(?s).*"+regexp.QuoteMeta("config file "+path+": run.smtp_port: line 2: cannot unmarshal !!str `abc` into int")+".*")
	c.Assert(out.String(), qt.Not(qt.Contains), "Usage:")
}

// TestRootCommand_HelpIgnoresConfigError pins that --help still works with a
// broken config file, so the operator can look up the flag to fix it.
func TestRootCommand_HelpIgnoresConfigError(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, "run:\n  smtp_port: abc\n")

	cmd := newRootCommand("run", "--help")
	var out bytes.Buffer
	cmd.SetOut(&out)
	cmd.SetErr(&out)

	c.Assert(cmd.Execute(), qt.IsNil)
	c.Assert(out.String(), qt.Contains, "--smtp-port")
}
