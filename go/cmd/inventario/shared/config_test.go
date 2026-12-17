package shared_test

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/inventario/shared"
)

// defaultsSection has a field of each kind the config structs use, every one
// with a default that is not the zero value.
type defaultsSection struct {
	Enabled bool          `yaml:"enabled" env:"ENABLED" env-default:"true"`
	Port    int           `yaml:"port" env:"PORT" env-default:"587"`
	Limit   int64         `yaml:"limit" env:"LIMIT" env-default:"1073741824"`
	Hour    int           `yaml:"hour" env:"HOUR" env-default:"-1"`
	Name    string        `yaml:"name" env:"NAME" env-default:"stub"`
	Timeout time.Duration `yaml:"timeout" env:"TIMEOUT" env-default:"30s"`
	Window  string        `yaml:"window" env:"WINDOW" env-default:"1h" env-empty:"unset"`
}

var builtInDefaults = defaultsSection{
	Enabled: true,
	Port:    587,
	Limit:   1 << 30,
	Hour:    -1,
	Name:    "stub",
	Timeout: 30 * time.Second,
	Window:  "1h",
}

// useConfigFile points the reader at a file holding content for the duration
// of the test and returns its path.
func useConfigFile(c *qt.C, content string) string {
	path := filepath.Join(c.TempDir(), "config.yaml")
	c.Assert(os.WriteFile(path, []byte(content), 0o600), qt.IsNil)
	restore := shared.GetConfigFile()
	c.Cleanup(func() { shared.SetConfigFile(restore) })
	shared.SetConfigFile(path)
	return path
}

func TestReadSection_DefaultsApplyWithoutFileOrEnv(t *testing.T) {
	c := qt.New(t)
	restore := shared.GetConfigFile()
	c.Cleanup(func() { shared.SetConfigFile(restore) })
	shared.SetConfigFile(filepath.Join(c.TempDir(), "absent.yaml"))

	var got defaultsSection
	c.Assert(shared.ReadSection("zeros", &got), qt.IsNil)

	c.Assert(got, qt.Equals, builtInDefaults)
}

func TestReadSection_FileZeroValuesWinOverDefaults(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, `
zeros:
  enabled: false
  port: 0
  limit: 0
  hour: 0
  name: ""
  timeout: 0s
  window: ""
`)

	got := builtInDefaults
	c.Assert(shared.ReadSection("zeros", &got), qt.IsNil)

	c.Assert(got, qt.Equals, defaultsSection{})
}

// TestReadSection_NullFileValueKeepsDefault pins that a key with no value is
// the same as no key.
func TestReadSection_NullFileValueKeepsDefault(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, `
zeros:
  enabled:
  name: ~
`)

	var got defaultsSection
	c.Assert(shared.ReadSection("zeros", &got), qt.IsNil)

	c.Assert(got, qt.Equals, builtInDefaults)
}

func TestReadSection_EnvWinsOverFile(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, `
zeros:
  enabled: true
  port: 25
  name: smtp
`)
	c.Setenv("INVENTARIO_ZEROS_ENABLED", "false")
	c.Setenv("INVENTARIO_ZEROS_PORT", "2525")

	var got defaultsSection
	c.Assert(shared.ReadSection("zeros", &got), qt.IsNil)

	c.Assert(got.Enabled, qt.IsFalse)
	c.Assert(got.Port, qt.Equals, 2525)
	c.Assert(got.Name, qt.Equals, "smtp")
}

// TestReadSection_EmptyEnvVarOverridesFileString pins that an environment
// variable set to an empty string is a value, for a string field the empty
// string.
func TestReadSection_EmptyEnvVarOverridesFileString(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, "zeros:\n  name: smtp\n")
	c.Setenv("INVENTARIO_ZEROS_NAME", "")

	var got defaultsSection
	c.Assert(shared.ReadSection("zeros", &got), qt.IsNil)

	c.Assert(got.Name, qt.Equals, "")
}

// TestReadSection_EmptyEnvVarIsUnsetForNonTextFields pins that an empty
// variable leaves a field that is not text, or a text field tagged
// env-empty:"unset", to the file value or the default.
func TestReadSection_EmptyEnvVarIsUnsetForNonTextFields(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, "zeros:\n  enabled: false\n  port: 2525\n")
	for _, name := range []string{"ENABLED", "PORT", "LIMIT", "HOUR", "TIMEOUT", "WINDOW"} {
		c.Setenv("INVENTARIO_ZEROS_"+name, "")
	}

	var got defaultsSection
	c.Assert(shared.ReadSection("zeros", &got), qt.IsNil)

	want := builtInDefaults
	want.Enabled = false
	want.Port = 2525
	c.Assert(got, qt.DeepEquals, want)
}

func TestReadSection_EmptyEnvVarKeepsFileValueOfTextFieldTaggedUnset(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, "zeros:\n  window: 30m\n")
	c.Setenv("INVENTARIO_ZEROS_WINDOW", "")

	var got defaultsSection
	c.Assert(shared.ReadSection("zeros", &got), qt.IsNil)

	c.Assert(got.Window, qt.Equals, "30m")
}

// TestReadSection_UnparseableEnvVarIsAnError pins that a variable that is not
// a value of its field's type is reported with its name, and that the other
// fields are still read.
func TestReadSection_UnparseableEnvVarIsAnError(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, "zeros:\n  enabled: false\n  name: smtp\n")
	c.Setenv("INVENTARIO_ZEROS_ENABLED", "maybe")
	c.Setenv("INVENTARIO_ZEROS_PORT", "2525")

	var got defaultsSection
	err := shared.ReadSection("zeros", &got)

	c.Assert(err, qt.ErrorMatches, regexp.QuoteMeta(`environment variable INVENTARIO_ZEROS_ENABLED: strconv.ParseBool: parsing "maybe": invalid syntax`))
	c.Assert(got.Enabled, qt.IsFalse)
	c.Assert(got.Port, qt.Equals, 2525)
	c.Assert(got.Name, qt.Equals, "smtp")
}

func TestReadSection_UnparseableFileValueIsAnErrorNamingTheKey(t *testing.T) {
	c := qt.New(t)
	path := useConfigFile(c, `
zeros:
  port: "abc"
  name: smtp
`)

	var got defaultsSection
	err := shared.ReadSection("zeros", &got)

	c.Assert(err, qt.ErrorMatches, regexp.QuoteMeta("config file "+path+": zeros.port: line 3: cannot unmarshal !!str `abc` into int"))
	c.Assert(got.Port, qt.Equals, 587)
	c.Assert(got.Name, qt.Equals, "smtp")
}

func TestReadSection_KeyWrittenTwiceIsAnError(t *testing.T) {
	c := qt.New(t)
	path := useConfigFile(c, `
zeros:
  enabled: false
  enabled: true
`)

	var got defaultsSection
	err := shared.ReadSection("zeros", &got)

	c.Assert(err, qt.ErrorMatches, regexp.QuoteMeta("config file "+path+": zeros.enabled: line 4: the key is already set at line 3"))
}

// TestReadSection_MergeKeyYieldsToExplicitKeys pins that a key written next
// to a merge key wins over the merged value, wherever it stands.
func TestReadSection_MergeKeyYieldsToExplicitKeys(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, `
base: &base
  port: 25
  name: merged
zeros:
  port: 2525
  <<: *base
`)

	var got defaultsSection
	c.Assert(shared.ReadSection("zeros", &got), qt.IsNil)

	c.Assert(got.Port, qt.Equals, 2525)
	c.Assert(got.Name, qt.Equals, "merged")
}

// TestReadSection_SectionMergedAtTheTopLevel pins that a section brought in
// by a merge key at the top level of the file is read, and that a section
// written at the top level wins over a merged one.
func TestReadSection_SectionMergedAtTheTopLevel(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, `
base: &base
  zeros:
    port: 2525
  other:
    port: 1
<<: *base
other:
  port: 2
`)

	var got defaultsSection
	c.Assert(shared.ReadSection("zeros", &got), qt.IsNil)
	var other defaultsSection
	c.Assert(shared.ReadSection("other", &other), qt.IsNil)

	c.Assert(got.Port, qt.Equals, 2525)
	c.Assert(other.Port, qt.Equals, 2)
}

// TestReadSection_ShadowedMergedValueIsNotParsed pins that a merged value a
// key of the section replaces is not parsed, so it cannot stop the command.
func TestReadSection_ShadowedMergedValueIsNotParsed(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, `
base: &base
  port: abc
  name: merged
zeros:
  <<: *base
  port: 2525
`)

	var got defaultsSection
	c.Assert(shared.ReadSection("zeros", &got), qt.IsNil)

	c.Assert(got.Port, qt.Equals, 2525)
	c.Assert(got.Name, qt.Equals, "merged")
}

// TestReadSection_FirstMergedSourceWins pins the order of a merge key with a
// list of sources: the first source that has a key gives its value.
func TestReadSection_FirstMergedSourceWins(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, `
a: &a
  port: 1
b: &b
  port: 2
  name: from-b
zeros:
  <<: [*a, *b]
`)

	var got defaultsSection
	c.Assert(shared.ReadSection("zeros", &got), qt.IsNil)

	c.Assert(got.Port, qt.Equals, 1)
	c.Assert(got.Name, qt.Equals, "from-b")
}

// TestReadSection_UnparseableMergedValueNamesTheKey pins that a merged value
// that is used and cannot be parsed is reported under the key of the section.
func TestReadSection_UnparseableMergedValueNamesTheKey(t *testing.T) {
	c := qt.New(t)
	path := useConfigFile(c, `
base: &base
  port: abc
zeros:
  <<: *base
`)

	var got defaultsSection
	err := shared.ReadSection("zeros", &got)

	c.Assert(err, qt.ErrorMatches, regexp.QuoteMeta("config file "+path+": zeros.port: line 3: cannot unmarshal !!str `abc` into int"))
}

// TestReadSection_CyclicMergeIsAnError pins that a merge key that brings in
// the mapping it is part of is reported, rather than followed for ever.
func TestReadSection_CyclicMergeIsAnError(t *testing.T) {
	c := qt.New(t)
	path := useConfigFile(c, `
zeros: &zeros
  <<: *zeros
  port: 2525
`)

	var got defaultsSection
	err := shared.ReadSection("zeros", &got)

	c.Assert(err, qt.ErrorMatches, regexp.QuoteMeta("config file "+path+": zeros.<<: line 3: the merge brings in a mapping it is part of"))
	c.Assert(got.Port, qt.Equals, 2525)
}

// TestReadSection_SourceMergedTwiceAtEveryLevel pins that a source merged
// more than once is resolved once: without that, each level doubles the work
// and these 40 levels never finish.
func TestReadSection_SourceMergedTwiceAtEveryLevel(t *testing.T) {
	c := qt.New(t)
	doc := "l0: &l0\n  port: 2525\n"
	for i := 1; i <= 40; i++ {
		doc += fmt.Sprintf("l%d: &l%d\n  <<: [*l%d, *l%d]\n", i, i, i-1, i-1)
	}
	useConfigFile(c, doc+"zeros:\n  <<: [*l40, *l40]\n")

	var got defaultsSection
	c.Assert(shared.ReadSection("zeros", &got), qt.IsNil)

	c.Assert(got.Port, qt.Equals, 2525)
}

// TestReadSection_KeyWrittenTwiceInAMergedSourceIsAnError pins that a merged
// mapping is held to the same rule as the section: a key written twice in it
// is reported, rather than one of the two values taken.
func TestReadSection_KeyWrittenTwiceInAMergedSourceIsAnError(t *testing.T) {
	c := qt.New(t)
	path := useConfigFile(c, `
base: &base
  port: 1
  port: 2
zeros:
  <<: *base
`)

	var got defaultsSection
	err := shared.ReadSection("zeros", &got)

	c.Assert(err, qt.ErrorMatches, regexp.QuoteMeta("config file "+path+": base.port: line 4: the key is already set at line 3"))
}

func TestReadSection_MergeKeyWrittenTwiceIsAnError(t *testing.T) {
	c := qt.New(t)
	path := useConfigFile(c, `
base: &base
  port: 25
other: &other
  name: merged
zeros:
  <<: *base
  <<: *other
`)

	var got defaultsSection
	err := shared.ReadSection("zeros", &got)

	c.Assert(err, qt.ErrorMatches, regexp.QuoteMeta("config file "+path+": zeros.<<: line 8: the key is already set at line 7"))
}

func TestReadVirtualSection_TopLevelKeyWrittenTwiceIsAnError(t *testing.T) {
	c := qt.New(t)
	path := useConfigFile(c, "db_dsn: \"memory://\"\ndb_dsn: \"postgres://db\"\n")

	var got shared.DatabaseConfig
	err := shared.ReadVirtualSection(".", &got)

	c.Assert(err, qt.ErrorMatches, regexp.QuoteMeta("config file "+path+": db_dsn: line 2: the key is already set at line 1"))
}

func TestReadSection_InvalidYAMLIsAnError(t *testing.T) {
	c := qt.New(t)
	path := useConfigFile(c, "zeros:\n  name: a: b\n")

	var got defaultsSection
	err := shared.ReadSection("zeros", &got)

	c.Assert(err, qt.ErrorMatches, regexp.QuoteMeta("config file "+path+": yaml: line 2: mapping values are not allowed in this context"))
	c.Assert(got, qt.Equals, builtInDefaults)
}

func TestReadSection_SectionThatIsNotAMappingIsAnError(t *testing.T) {
	c := qt.New(t)
	path := useConfigFile(c, "zeros: abc\n")

	var got defaultsSection
	err := shared.ReadSection("zeros", &got)

	c.Assert(err, qt.ErrorMatches, regexp.QuoteMeta("config file "+path+": zeros: line 1: cannot unmarshal !!str `abc` into shared_test.defaultsSection"))
}

// TestReadSection_DottedSubcommandSection pins the form a subcommand's
// section takes in the file: one top-level key with dots in it.
func TestReadSection_DottedSubcommandSection(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, `
backoffice.bootstrap:
  name: from-file
`)

	var got defaultsSection
	c.Assert(shared.ReadSection("backoffice.bootstrap", &got), qt.IsNil)

	c.Assert(got.Name, qt.Equals, "from-file")
}

func TestReadSection_NestedSubcommandSectionIsAnError(t *testing.T) {
	cases := []struct {
		name    string
		section string
		content string
		line    int
		outer   string
	}{
		{
			name:    "two levels",
			section: "backoffice.bootstrap",
			content: "addr: x\nbackoffice:\n  bootstrap:\n    name: from-file\n",
			line:    2,
			outer:   "backoffice",
		},
		{
			name:    "three levels",
			section: "backoffice.mfa.setup",
			content: "backoffice:\n  mfa:\n    setup:\n      name: from-file\n",
			line:    1,
			outer:   "backoffice",
		},
		{
			name:    "dotted outer key",
			section: "backoffice.mfa.setup",
			content: "backoffice.mfa:\n  setup:\n    name: from-file\n",
			line:    1,
			outer:   "backoffice.mfa",
		},
		{
			name:    "under another section",
			section: "migrate.data",
			content: "migrate:\n  dry_run: true\n  data:\n    name: from-file\n",
			line:    1,
			outer:   "migrate",
		},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			path := useConfigFile(c, tc.content)

			var got defaultsSection
			err := shared.ReadSection(tc.section, &got)

			c.Assert(err, qt.ErrorMatches, regexp.QuoteMeta(fmt.Sprintf(
				`config file %s: line %d: the %s section is written as keys nested under "%s:", which are not read; write it as one top-level key, "%s:"`,
				path, tc.line, tc.section, tc.outer, tc.section)))
			c.Assert(got.Name, qt.Equals, "stub")
		})
	}
}

// TestReadVirtualSection_TopLevelKeys reads the keys at the top level of the
// file, where a zero value wins over the default too.
func TestReadVirtualSection_TopLevelKeys(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, `
db_dsn: ""
run:
  addr: ":9999"
`)
	c.Setenv("INVENTARIO_DB_DSN", "")
	c.Assert(os.Unsetenv("INVENTARIO_DB_DSN"), qt.IsNil)

	var got shared.DatabaseConfig
	c.Assert(shared.ReadVirtualSection(".", &got), qt.IsNil)

	c.Assert(got.DBDSN, qt.Equals, "")
}

// TestTryReadSection_StopsTheCommand pins the path from a value that cannot
// be parsed to a failed command: TryReadSection keeps the error, and the
// root command's PersistentPreRunE returns it without the usage text.
func TestTryReadSection_StopsTheCommand(t *testing.T) {
	c := qt.New(t)
	shared.ResetConfigErrorsForTesting(c)
	path := useConfigFile(c, "trysection:\n  port: abc\n")

	var got defaultsSection
	shared.TryReadSection("trysection", &got)

	c.Assert(shared.ConfigError(), qt.ErrorMatches,
		"(?s).*"+regexp.QuoteMeta("config file "+path+": trysection.port: line 2: cannot unmarshal !!str `abc` into int")+".*")
	cmd := &cobra.Command{Use: "run"}
	(&cobra.Command{Use: "inventario"}).AddCommand(cmd)
	c.Assert(shared.RejectConfigErrors(cmd, nil), qt.ErrorMatches, "(?s).*trysection.port.*")
	c.Assert(cmd.SilenceUsage, qt.IsTrue)
}

// ptrBoolSection mirrors backoffice.bootstrap's MFAEnforced: a *bool with
// only a yaml tag, so an omitted key stays nil, next to a string with an
// env binding.
type ptrBoolSection struct {
	MFAEnforced *bool  `yaml:"mfa_enforced"`
	Email       string `yaml:"email" env:"EMAIL"`
}

// TestReadSection_PtrBoolWithoutEnvTag pins that a *bool without an env tag
// ignores an environment variable of its name, stays nil when the file omits
// it, and takes an explicit false from the file.
func TestReadSection_PtrBoolWithoutEnvTag(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, "ptrsection.omitted:\n  email: a@example.com\nptrsection.set:\n  mfa_enforced: false\n")
	c.Setenv("INVENTARIO_PTRSECTION_OMITTED_EMAIL", "ops@example.com")
	c.Setenv("INVENTARIO_PTRSECTION_OMITTED_MFA_ENFORCED", "false")

	var omitted, set ptrBoolSection
	c.Assert(shared.ReadSection("ptrsection.omitted", &omitted), qt.IsNil)
	c.Assert(shared.ReadSection("ptrsection.set", &set), qt.IsNil)

	c.Assert(omitted.MFAEnforced, qt.IsNil)
	c.Assert(omitted.Email, qt.Equals, "ops@example.com")
	c.Assert(set.MFAEnforced, qt.DeepEquals, new(false))
}

// ptrBoolEnvSection gives a *bool an env tag. cleanenv cannot parse into a
// pointer, so a set variable is an error; the test keeps that in view for
// anyone who adds the tag to MFAEnforced.
type ptrBoolEnvSection struct {
	MFAEnforced *bool `yaml:"mfa_enforced" env:"MFA_ENFORCED"`
}

func TestReadSection_PtrBoolWithEnvTagIsAnErrorWhenSet(t *testing.T) {
	c := qt.New(t)
	useConfigFile(c, "")
	c.Setenv("INVENTARIO_PTRENV_MFA_ENFORCED", "false")

	var got ptrBoolEnvSection
	err := shared.ReadSection("ptrenv", &got)

	c.Assert(err, qt.ErrorMatches, `environment variable INVENTARIO_PTRENV_MFA_ENFORCED: unsupported type .*`)
}
