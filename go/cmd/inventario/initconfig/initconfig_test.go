package initconfig_test

import (
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"regexp"
	"slices"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/ilyakaznacheev/cleanenv"
	"github.com/spf13/cobra"

	backofficebootstrap "go.5x5.cz/inventario/cmd/inventario/backoffice/bootstrap"
	"go.5x5.cz/inventario/cmd/inventario/initconfig"
	"go.5x5.cz/inventario/cmd/inventario/run/bootstrap"
	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/internal/defaults"
)

// TestRenderSampleConfig_EveryKeyApplies renders the init-config template with
// values that differ from the defaults, loads the file the way `inventario run`
// does, and checks that every key in it is one the reader knows and that every
// value reaches the loaded configuration. A key the reader ignores (a key
// written with dashes, say) fails here instead of silently keeping its default.
func TestRenderSampleConfig_EveryKeyApplies(t *testing.T) {
	c := qt.New(t)
	clearInventarioEnv(c)

	rendered, err := initconfig.RenderSampleConfig(nonDefaultValues())
	c.Assert(err, qt.IsNil)

	top, run := configKeys(c, rendered)
	c.Assert(top, qt.Not(qt.HasLen), 0)
	c.Assert(run, qt.Not(qt.HasLen), 0)

	gotDB, gotRun := loadConfig(c, writeConfig(c, rendered))
	baseDB, baseRun := loadConfig(c, filepath.Join(c.TempDir(), "absent.yaml"))

	c.Check(unknownKeys(top, tagValues(gotDB)), qt.HasLen, 0)
	c.Check(unknownKeys(run, tagValues(gotRun)), qt.HasLen, 0)
	assertValuesApply(c, top, tagValues(gotDB))
	assertValuesApply(c, run, tagValues(gotRun))
	assertValuesDifferFromDefaults(c, top, tagValues(baseDB))
	assertValuesDifferFromDefaults(c, run, tagValues(baseRun))
}

// TestDeploymentGuideConfigExample_EveryKeyIsKnown checks that every key in the
// config.yaml example of DEPLOYMENT.md is a yaml tag of the configuration that
// `inventario run` loads, and that the example decodes into it.
func TestDeploymentGuideConfigExample_EveryKeyIsKnown(t *testing.T) {
	c := qt.New(t)

	example := deploymentGuideConfigExamples(c)[0]

	top, run := configKeys(c, example)
	c.Assert(run, qt.Not(qt.HasLen), 0)

	var decoded struct {
		shared.DatabaseConfig `yaml:",inline"`

		Run bootstrap.Config `yaml:"run"`
	}
	c.Assert(cleanenv.ParseYAML(strings.NewReader(example), &decoded), qt.IsNil)

	c.Check(unknownKeys(top, tagValues(decoded.DatabaseConfig)), qt.HasLen, 0)
	c.Check(unknownKeys(run, tagValues(decoded.Run)), qt.HasLen, 0)
	assertValuesApply(c, top, tagValues(decoded.DatabaseConfig))
	assertValuesApply(c, run, tagValues(decoded.Run))
}

// TestDeploymentGuideSectionExample_Applies loads the command section example
// of DEPLOYMENT.md through the reader the command uses and checks that every
// key in it reaches the configuration of `inventario backoffice bootstrap`.
func TestDeploymentGuideSectionExample_Applies(t *testing.T) {
	c := qt.New(t)
	clearInventarioEnv(c)
	example := deploymentGuideConfigExamples(c)[1]

	var sections map[string]map[string]any
	c.Assert(cleanenv.ParseYAML(strings.NewReader(example), &sections), qt.IsNil)
	c.Assert(sections, qt.HasLen, 1)
	keys, ok := sections["backoffice.bootstrap"]
	c.Assert(ok, qt.IsTrue, qt.Commentf("the example has no backoffice.bootstrap section"))
	c.Assert(keys, qt.Not(qt.HasLen), 0)

	restore := shared.GetConfigFile()
	c.Cleanup(func() { shared.SetConfigFile(restore) })
	shared.SetConfigFile(filepath.Join(c.TempDir(), "absent.yaml"))
	var base backofficebootstrap.Config
	c.Assert(shared.ReadSection("backoffice.bootstrap", &base), qt.IsNil)
	shared.SetConfigFile(writeConfig(c, example))
	var cfg backofficebootstrap.Config
	c.Assert(shared.ReadSection("backoffice.bootstrap", &cfg), qt.IsNil)

	got := tagValues(cfg)
	c.Check(unknownKeys(keys, got), qt.HasLen, 0)
	assertValuesApply(c, keys, got)
	assertValuesDifferFromDefaults(c, keys, tagValues(base))
}

// deploymentGuideConfigExamples returns the two config.yaml examples of the
// configuration file section of DEPLOYMENT.md: the run settings, then a
// command section.
func deploymentGuideConfigExamples(c *qt.C) []string {
	guide, err := os.ReadFile("../../../../DEPLOYMENT.md")
	c.Assert(err, qt.IsNil)
	examples := yamlBlocksAfter(c, string(guide), "### Configuration File")
	c.Assert(examples, qt.HasLen, 2)
	return examples
}

// nonDefaultValues returns a configuration in which every value the template
// renders differs from its default.
func nonDefaultValues() defaults.Config {
	cfg := defaults.New()
	cfg.Database.DSN = "postgres://inventario:secret@db.example.com:5432/inventario?sslmode=require"
	cfg.Server.Addr = ":8443"
	cfg.Server.UploadLocation = "file:///srv/inventario/uploads?create_dir=1"
	cfg.Server.JWTSecret = strings.Repeat("j", 64)
	cfg.Server.FileSigningKey = strings.Repeat("f", 64)
	cfg.Server.FileURLExpiration = "45m"
	cfg.Workers.MaxConcurrentExports = 7
	cfg.Workers.MaxConcurrentImports = 6
	cfg.Workers.MaxConcurrentRestores = 5
	cfg.Workers.ExportPollInterval = "11s"
	cfg.Workers.ImportPollInterval = "12s"
	cfg.Workers.RestorePollInterval = "13s"
	cfg.Workers.RefreshTokenCleanupInterval = "2h"
	cfg.ThumbnailGeneration.MaxConcurrentPerUser = 3
	cfg.ThumbnailGeneration.RateLimitPerMinute = 40
	cfg.ThumbnailGeneration.BatchSize = 20
	cfg.ThumbnailGeneration.PollInterval = "7s"
	cfg.ThumbnailGeneration.CleanupInterval = "15m"
	cfg.ThumbnailGeneration.JobRetentionPeriod = "48h"
	cfg.ThumbnailGeneration.JobBatchTimeout = "40s"
	cfg.ThumbnailGeneration.DetachedJobTimeout = "3m"
	return cfg
}

// clearInventarioEnv unsets every INVENTARIO_ variable for the duration of the
// test, so the loaded values come from the config file and the defaults alone.
func clearInventarioEnv(c *qt.C) {
	for _, kv := range os.Environ() {
		name, _, _ := strings.Cut(kv, "=")
		if strings.HasPrefix(name, "INVENTARIO_") {
			c.Setenv(name, "")
			c.Assert(os.Unsetenv(name), qt.IsNil)
		}
	}
}

func writeConfig(c *qt.C, content string) string {
	path := filepath.Join(c.TempDir(), "config.yaml")
	c.Assert(os.WriteFile(path, []byte(content), 0o600), qt.IsNil)
	return path
}

// loadConfig reads db_dsn and the run section from the config file at path
// through the code `inventario run` uses to register its flags, after
// checking that the reader reports no error for them.
func loadConfig(c *qt.C, path string) (shared.DatabaseConfig, bootstrap.Config) {
	restore := shared.GetConfigFile()
	c.Cleanup(func() { shared.SetConfigFile(restore) })
	shared.SetConfigFile(path)
	c.Assert(shared.ReadVirtualSection(".", new(shared.DatabaseConfig)), qt.IsNil)
	c.Assert(shared.ReadSection("run", new(bootstrap.Config)), qt.IsNil)

	var dbCfg shared.DatabaseConfig
	var runCfg bootstrap.Config
	bootstrap.RegisterFlags(&cobra.Command{Use: "run"}, &runCfg, &dbCfg)
	return dbCfg, runCfg
}

// configKeys parses content as YAML and returns its top-level keys other than
// run, and the keys under run.
func configKeys(c *qt.C, content string) (top, run map[string]any) {
	c.Assert(cleanenv.ParseYAML(strings.NewReader(content), &top), qt.IsNil)
	run, ok := top["run"].(map[string]any)
	c.Assert(ok, qt.IsTrue, qt.Commentf("the file has no run section"))
	delete(top, "run")
	return top, run
}

// tagValues maps the yaml tag of each field of the struct v to the field's
// value as text.
func tagValues(v any) map[string]string {
	rv := reflect.ValueOf(v)
	values := make(map[string]string, rv.NumField())
	for i := range rv.NumField() {
		name, _, _ := strings.Cut(rv.Type().Field(i).Tag.Get("yaml"), ",")
		values[name] = fmt.Sprint(rv.Field(i).Interface())
	}
	return values
}

// unknownKeys returns the keys that are not a yaml tag of the loaded struct,
// sorted.
func unknownKeys(keys map[string]any, known map[string]string) []string {
	var unknown []string
	for key := range keys {
		if _, ok := known[key]; !ok {
			unknown = append(unknown, key)
		}
	}
	slices.Sort(unknown)
	return unknown
}

func assertValuesApply(c *qt.C, keys map[string]any, got map[string]string) {
	for key, value := range keys {
		c.Check(got[key], qt.Equals, fmt.Sprint(value), qt.Commentf("key %q", key))
	}
}

// assertValuesDifferFromDefaults fails for a key whose value equals what the
// configuration holds without the file, since such a key would pass
// assertValuesApply even if the reader ignored it.
func assertValuesDifferFromDefaults(c *qt.C, keys map[string]any, base map[string]string) {
	for key, value := range keys {
		c.Check(base[key], qt.Not(qt.Equals), fmt.Sprint(value), qt.Commentf("key %q: pick a test value that differs from the default", key))
	}
}

// nextHeading finds the next level 2 or level 3 heading of a markdown
// document; a single # starts a comment in the yaml blocks.
var nextHeading = regexp.MustCompile(`\n#{2,3} `)

// yamlBlocksAfter returns the fenced yaml blocks between heading and the next
// heading.
func yamlBlocksAfter(c *qt.C, doc, heading string) []string {
	_, rest, found := strings.Cut(doc, heading)
	c.Assert(found, qt.IsTrue, qt.Commentf("no %q heading", heading))
	if loc := nextHeading.FindStringIndex(rest); loc != nil {
		rest = rest[:loc[0]]
	}
	var blocks []string
	for {
		var block string
		_, rest, found = strings.Cut(rest, "```yaml\n")
		if !found {
			return blocks
		}
		block, rest, found = strings.Cut(rest, "```")
		c.Assert(found, qt.IsTrue, qt.Commentf("a yaml block after %q is not closed", heading))
		blocks = append(blocks, block)
	}
}
