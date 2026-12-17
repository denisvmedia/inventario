package shared

import (
	"errors"
	"fmt"
	"log/slog"
	"maps"
	"reflect"
	"slices"
	"strings"
	"sync"

	"github.com/go-extras/errx"
	"github.com/spf13/cobra"
)

var envPrefix = "INVENTARIO"

func SetEnvPrefix(prefix string) {
	envPrefix = prefix
}

var configFile = "config.yaml"

func SetConfigFile(file string) {
	configFile = file
}

func GetConfigFile() string {
	return configFile
}

// ReadSection fills target, a pointer to a struct, from the top-level key
// sectionName of the config file and from the environment. The key of a
// subcommand's section has dots in it ("backoffice.bootstrap:"); the same
// section written as nested keys ("backoffice:" with "bootstrap:" under it)
// is an error.
//
// Each field takes the first of these that is set: the environment variable
// its env tag names, prefixed with the section ("INVENTARIO_RUN_" for "run");
// the key its yaml tag names in the section; the value of its env-default
// tag. A value in the file wins over the default even when it is false, 0 or
// empty. An environment variable set to an empty string sets a text field to
// the empty string and counts as unset for any other field, and for a text
// field tagged env-empty:"unset".
//
// target is overwritten whatever happens. A value that cannot be parsed keeps
// the default and is reported in the returned error, which names the key or
// the variable; the other fields are still read.
func ReadSection(sectionName string, target any) error {
	replacer := strings.NewReplacer(".", "_", "-", "_")
	prefix := replacer.Replace(fmt.Sprintf("%s_%s_", envPrefix, strings.ToUpper(sectionName)))
	slog.Debug("Reading section", "section", sectionName, "env_prefix", prefix)
	return readSection(sectionName, prefix, target)
}

// TryReadSection is ReadSection for a command's constructor, which has no
// way to fail: it keeps the error for ConfigError.
func TryReadSection(sectionName string, target any) {
	recordReadError(ReadSection(sectionName, target))
}

// ReadVirtualSection is ReadSection for fields whose keys are at the top
// level of the config file. sectionName only sets the environment prefix:
// "." or "" for none past INVENTARIO_, as in INVENTARIO_DB_DSN.
func ReadVirtualSection(sectionName string, target any) error {
	replacer := strings.NewReplacer(".", "_", "-", "_")
	var prefix string
	if sectionName == "." || sectionName == "" {
		prefix = envPrefix + "_"
	} else {
		prefix = fmt.Sprintf("%s_%s_", envPrefix, strings.ToUpper(sectionName))
	}
	prefix = replacer.Replace(prefix)
	slog.Debug("Reading virtual section", "section", sectionName, "env_prefix", prefix)
	return readSection("", prefix, target)
}

// TryReadVirtualSection is ReadVirtualSection for a command's constructor: it
// keeps the error for ConfigError.
func TryReadVirtualSection(sectionName string, target any) {
	recordReadError(ReadVirtualSection(sectionName, target))
}

// readSection reads the section at the top-level key fileKey of the config
// file, or the top level itself when fileKey is empty, into target. Defaults
// come first, then the file, then the environment, so each one that sets a
// field overrides the one before it.
func readSection(fileKey, envPrefixFull string, target any) error {
	targetValue := reflect.ValueOf(target).Elem()
	section := reflect.New(targetValue.Type()).Elem()
	fields := configFields(section, envPrefixFull)

	errs := []error{applyDefaults(fields)}
	errs = append(errs, readConfigFile(configFile, fileKey, section)...)
	errs = append(errs, applyEnv(fields))

	targetValue.Set(section)
	return errors.Join(errs...)
}

var (
	readErrorsMu sync.Mutex
	readErrors   = map[string]error{}
)

// recordReadError keeps each error of err once: several commands read the
// same section, and each read reports the same problem again.
func recordReadError(err error) {
	if err == nil {
		return
	}
	if joined, ok := err.(interface{ Unwrap() []error }); ok {
		for _, e := range joined.Unwrap() {
			recordReadError(e)
		}
		return
	}
	readErrorsMu.Lock()
	defer readErrorsMu.Unlock()
	readErrors[err.Error()] = err
}

// ErrConfig classifies what ConfigError returns.
var ErrConfig = errx.NewSentinel("config error")

// ConfigError returns what TryReadSection and TryReadVirtualSection could not
// read, or nil. The root command returns it before any subcommand runs, so a
// config file or an environment variable that cannot be parsed stops the
// command instead of leaving a setting at its default.
func ConfigError() error {
	readErrorsMu.Lock()
	defer readErrorsMu.Unlock()
	errs := make([]error, 0, len(readErrors))
	for _, key := range slices.Sorted(maps.Keys(readErrors)) {
		errs = append(errs, readErrors[key])
	}
	return errx.Classify(errors.Join(errs...), ErrConfig)
}

// ExecuteRoot runs the root command root and returns its error. A command
// that fails before RejectConfigErrors runs, on an unknown command, a missing
// argument or a flag that does not parse, would hide a config error behind
// its own, so ExecuteRoot prints the config error after cobra's and returns
// both. Help and shell completion stay exempt.
func ExecuteRoot(root *cobra.Command) error {
	cmd, err := root.ExecuteC()
	if err == nil || errors.Is(err, ErrConfig) || isHelpOrCompletion(cmd) {
		return err
	}
	cfgErr := ConfigError()
	if cfgErr == nil {
		return err
	}
	cmd.PrintErrln(cmd.ErrPrefix(), cfgErr.Error())
	return errors.Join(err, cfgErr)
}

// RejectConfigErrors is the PersistentPreRunE of a root command: it returns
// ConfigError, without the usage text, which says nothing about a config
// problem. Help and shell completion still work, so the operator can look up
// the setting to fix.
func RejectConfigErrors(cmd *cobra.Command, _ []string) error {
	if readsNoConfig(cmd) {
		return nil
	}
	err := ConfigError()
	if err != nil {
		cmd.SilenceUsage = true
	}
	return err
}

// HelpOnlyAnnotation marks a command whose RunE only prints its help, such as
// a group of subcommands; RejectConfigErrors lets it run.
const HelpOnlyAnnotation = "inventario/help-only"

// readsNoConfig reports the commands that only print help or completions:
// the bare root command, a command marked with HelpOnlyAnnotation, cobra's
// help command, its completion commands and the hidden requests a shell
// sends for completions.
func readsNoConfig(cmd *cobra.Command) bool {
	return cmd == cmd.Root() || cmd.Annotations[HelpOnlyAnnotation] != "" || isHelpOrCompletion(cmd)
}

// isHelpOrCompletion reports cobra's help command, its completion commands
// and the hidden requests a shell sends for completions.
func isHelpOrCompletion(cmd *cobra.Command) bool {
	for c := cmd; c != nil; c = c.Parent() {
		switch c.Name() {
		case "help", "completion", cobra.ShellCompRequestCmd, cobra.ShellCompNoDescRequestCmd:
			return true
		}
	}
	return false
}

// testingCleanup is the part of testing.TB that ResetConfigErrorsForTesting
// needs.
type testingCleanup interface {
	Cleanup(func())
}

// ResetConfigErrorsForTesting empties what ConfigError returns, now and when
// the test ends, so a test that records a config error does not leak it into
// the next one.
func ResetConfigErrorsForTesting(t testingCleanup) {
	reset := func() {
		readErrorsMu.Lock()
		defer readErrorsMu.Unlock()
		clear(readErrors)
	}
	reset()
	t.Cleanup(reset)
}
