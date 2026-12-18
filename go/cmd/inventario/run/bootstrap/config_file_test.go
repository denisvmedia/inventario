package bootstrap_test

import (
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/inventario/run/bootstrap"
	"go.5x5.cz/inventario/cmd/inventario/shared"
)

// clearRunEnv unsets every INVENTARIO_ variable for the duration of the test,
// so the values come from the config file and the defaults alone.
func clearRunEnv(c *qt.C) {
	for _, kv := range os.Environ() {
		name, _, _ := strings.Cut(kv, "=")
		if strings.HasPrefix(name, "INVENTARIO_") {
			c.Setenv(name, "")
			c.Assert(os.Unsetenv(name), qt.IsNil)
		}
	}
}

// useRunConfigFile points the reader at a file holding content for the
// duration of the test.
func useRunConfigFile(c *qt.C, content string) {
	path := filepath.Join(c.TempDir(), "config.yaml")
	c.Assert(os.WriteFile(path, []byte(content), 0o600), qt.IsNil)
	restore := shared.GetConfigFile()
	c.Cleanup(func() { shared.SetConfigFile(restore) })
	shared.SetConfigFile(path)
}

// zeroYAML is the zero value of t written as YAML.
func zeroYAML(t reflect.Type) string {
	switch t.Kind() {
	case reflect.Bool:
		return "false"
	case reflect.String:
		return `""`
	default:
		return "0"
	}
}

// TestReadSection_RunFileZeroValuesWinOverDefaults writes false, 0 or "" for
// every key of the run section whose default is something else, and checks
// that each value reaches the struct the section is read into.
func TestReadSection_RunFileZeroValuesWinOverDefaults(t *testing.T) {
	c := qt.New(t)
	clearRunEnv(c)

	useRunConfigFile(c, "")
	var defaults bootstrap.Config
	c.Assert(shared.ReadSection("run", &defaults), qt.IsNil)

	var lines, fields []string
	dv := reflect.ValueOf(defaults)
	for i := range dv.NumField() {
		f := dv.Type().Field(i)
		key, _, _ := strings.Cut(f.Tag.Get("yaml"), ",")
		if key == "" || key == "-" || dv.Field(i).IsZero() {
			continue
		}
		lines = append(lines, fmt.Sprintf("  %s: %s", key, zeroYAML(f.Type)))
		fields = append(fields, f.Name)
	}
	for _, name := range []string{"SMTPUseTLS", "EnableAPIDocs", "MagicLinkLoginEnabled", "FeatureCurrencyMigration", "WeeklyDigestSendHourUTC", "SMTPPort"} {
		c.Assert(fields, qt.Contains, name)
	}

	useRunConfigFile(c, "run:\n"+strings.Join(lines, "\n")+"\n")
	var got bootstrap.Config
	c.Assert(shared.ReadSection("run", &got), qt.IsNil)

	gv := reflect.ValueOf(got)
	for _, name := range fields {
		c.Check(gv.FieldByName(name).IsZero(), qt.IsTrue, qt.Commentf("field %s keeps %v", name, gv.FieldByName(name)))
	}
}

// TestRegisterFlags_FileFalseAndZeroApply goes through the path `inventario
// run` takes, defaults included, and checks the loaded values and the flag
// defaults --help prints.
func TestRegisterFlags_FileFalseAndZeroApply(t *testing.T) {
	c := qt.New(t)
	clearRunEnv(c)
	useRunConfigFile(c, `
run:
  smtp_use_tls: false
  enable_api_docs: false
  magic_link_login_enabled: false
  feature_currency_migration: false
  weekly_digest_send_hour_utc: 0
`)

	cmd := &cobra.Command{Use: "run"}
	var cfg bootstrap.Config
	var dbCfg shared.DatabaseConfig
	bootstrap.RegisterFlags(cmd, &cfg, &dbCfg)

	c.Assert(cfg.SMTPUseTLS, qt.IsFalse)
	c.Assert(cfg.EnableAPIDocs, qt.IsFalse)
	c.Assert(cfg.MagicLinkLoginEnabled, qt.IsFalse)
	c.Assert(cfg.FeatureCurrencyMigration, qt.IsFalse)
	c.Assert(cfg.WeeklyDigestSendHourUTC, qt.Equals, 0)
	flags := cmd.PersistentFlags()
	c.Assert(flags.Lookup("smtp-use-tls").DefValue, qt.Equals, "false")
	c.Assert(flags.Lookup("enable-api-docs").DefValue, qt.Equals, "false")
	c.Assert(flags.Lookup("magic-link-login-enabled").DefValue, qt.Equals, "false")
	c.Assert(flags.Lookup("weekly-digest-send-hour-utc").DefValue, qt.Equals, "0")
}

// TestRegisterFlags_Precedence pins flag over environment over file over
// default.
func TestRegisterFlags_Precedence(t *testing.T) {
	c := qt.New(t)
	clearRunEnv(c)
	useRunConfigFile(c, `
run:
  addr: ":1111"
  probe_addr: ":1112"
  smtp_use_tls: false
  smtp_port: 25
`)
	c.Setenv("INVENTARIO_RUN_ADDR", ":2222")
	c.Setenv("INVENTARIO_RUN_SMTP_USE_TLS", "true")

	cmd := &cobra.Command{Use: "run"}
	var cfg bootstrap.Config
	var dbCfg shared.DatabaseConfig
	bootstrap.RegisterFlags(cmd, &cfg, &dbCfg)
	c.Assert(cmd.ParseFlags([]string{"--addr=:3333"}), qt.IsNil)

	c.Assert(cfg.Addr, qt.Equals, ":3333")
	c.Assert(cfg.ProbeAddr, qt.Equals, ":1112")
	c.Assert(cfg.SMTPUseTLS, qt.IsTrue)
	c.Assert(cfg.SMTPPort, qt.Equals, 25)
	c.Assert(cfg.EmailQueueWorkers, qt.Equals, 5)
}

// TestRegisterFlags_ZeroUploadLimitFlagMeansDefault pins that
// --max-upload-bytes=0 means the default, as a 0 in the file or the
// environment does, rather than turning the limit off.
func TestRegisterFlags_ZeroUploadLimitFlagMeansDefault(t *testing.T) {
	c := qt.New(t)
	clearRunEnv(c)
	useRunConfigFile(c, "run:\n  max_upload_bytes: 5242880\n")

	cmd := &cobra.Command{Use: "run"}
	var cfg bootstrap.Config
	var dbCfg shared.DatabaseConfig
	bootstrap.RegisterFlags(cmd, &cfg, &dbCfg)
	c.Assert(cmd.ParseFlags([]string{"--max-upload-bytes=0"}), qt.IsNil)

	c.Assert(cfg.UploadLimit(), qt.Equals, int64(1<<30))
}

func TestRegisterFlags_NegativeUploadLimitFlagDisablesTheLimit(t *testing.T) {
	c := qt.New(t)
	clearRunEnv(c)
	useRunConfigFile(c, "run:\n  max_upload_bytes: 5242880\n")

	cmd := &cobra.Command{Use: "run"}
	var cfg bootstrap.Config
	var dbCfg shared.DatabaseConfig
	bootstrap.RegisterFlags(cmd, &cfg, &dbCfg)
	c.Assert(cmd.ParseFlags([]string{"--max-upload-bytes=-1"}), qt.IsNil)

	c.Assert(cfg.UploadLimit(), qt.Equals, int64(-1))
}

// emptyEnvUnsetKeys are the text settings other than durations that carry
// env-empty:"unset": keys whose empty variable, which the Compose files pass
// when .env has none, must not replace the value in the config file.
var emptyEnvUnsetKeys = map[string]bool{
	"BackupSigningKey": true,
}

// TestConfig_DurationTextFieldsTreatEmptyEnvAsUnset pins that every run
// setting that holds a duration as text carries env-empty:"unset", so an
// empty environment variable leaves it to the file value or the default as
// it does for a number, and that no other text setting carries the tag
// except the ones in emptyEnvUnsetKeys. It recognizes a duration by its
// default, so a new duration setting needs one in SetDefaults, which
// TestConfigSetDefaults_EmptyDurationTextMeansDefault asks of every tagged
// duration too.
func TestConfig_DurationTextFieldsTreatEmptyEnvAsUnset(t *testing.T) {
	c := qt.New(t)
	clearRunEnv(c)
	useRunConfigFile(c, "")
	var cfg bootstrap.Config
	c.Assert(shared.ReadSection("run", &cfg), qt.IsNil)
	cfg.SetDefaults()

	v := reflect.ValueOf(cfg)
	for i := range v.NumField() {
		field := v.Type().Field(i)
		if field.Type.Kind() != reflect.String {
			continue
		}
		_, err := time.ParseDuration(v.Field(i).String())
		c.Check(field.Tag.Get("env-empty") == "unset", qt.Equals, err == nil || emptyEnvUnsetKeys[field.Name],
			qt.Commentf("%s defaults to %q", field.Name, v.Field(i).String()))
	}
}

// TestConfigSetDefaults_EmptyDurationTextMeansDefault pins that an empty
// value from the config file gives every duration held as text its default,
// as an empty environment variable does.
func TestConfigSetDefaults_EmptyDurationTextMeansDefault(t *testing.T) {
	c := qt.New(t)
	var cfg bootstrap.Config
	cfg.SetDefaults()

	v := reflect.ValueOf(cfg)
	for i := range v.NumField() {
		field := v.Type().Field(i)
		if field.Tag.Get("env-empty") != "unset" || emptyEnvUnsetKeys[field.Name] {
			continue
		}
		_, err := time.ParseDuration(v.Field(i).String())
		c.Check(err, qt.IsNil, qt.Commentf("%s", field.Name))
	}
}

func TestRegisterFlags_EmptyEnvVarKeepsFileDuration(t *testing.T) {
	c := qt.New(t)
	clearRunEnv(c)
	useRunConfigFile(c, "run:\n  export_poll_interval: 30s\n  file_url_expiration: 30m\n")
	c.Setenv("INVENTARIO_RUN_EXPORT_POLL_INTERVAL", "")
	c.Setenv("INVENTARIO_RUN_FILE_URL_EXPIRATION", "")

	cmd := &cobra.Command{Use: "run"}
	var cfg bootstrap.Config
	var dbCfg shared.DatabaseConfig
	bootstrap.RegisterFlags(cmd, &cfg, &dbCfg)
	c.Assert(cmd.ParseFlags(nil), qt.IsNil)

	c.Assert(cfg.ExportPollInterval, qt.Equals, "30s")
	c.Assert(cfg.FileURLExpiration, qt.Equals, "30m")
}

// The Compose files pass INVENTARIO_RUN_BACKUP_SIGNING_KEY empty when .env
// has no key. That must not replace a key in the config file: the server
// would make a new key at every start, and earlier backups would no longer
// import.
func TestRegisterFlags_EmptyEnvVarKeepsFileBackupSigningKey(t *testing.T) {
	c := qt.New(t)
	clearRunEnv(c)
	const key = "3a7bd3e2360a3d29eea436fcfb7e44c735d117c42d1c1835420b6b9942dd4f1b"
	useRunConfigFile(c, "run:\n  backup_signing_key: "+key+"\n")
	c.Setenv("INVENTARIO_RUN_BACKUP_SIGNING_KEY", "")

	cmd := &cobra.Command{Use: "run"}
	var cfg bootstrap.Config
	var dbCfg shared.DatabaseConfig
	bootstrap.RegisterFlags(cmd, &cfg, &dbCfg)
	c.Assert(cmd.ParseFlags(nil), qt.IsNil)

	c.Assert(cfg.BackupSigningKey, qt.Equals, key)
}

func TestRegisterFlags_EnvVarReplacesFileBackupSigningKey(t *testing.T) {
	c := qt.New(t)
	clearRunEnv(c)
	const fileKey = "3a7bd3e2360a3d29eea436fcfb7e44c735d117c42d1c1835420b6b9942dd4f1b"
	const envKey = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	useRunConfigFile(c, "run:\n  backup_signing_key: "+fileKey+"\n")
	c.Setenv("INVENTARIO_RUN_BACKUP_SIGNING_KEY", envKey)

	cmd := &cobra.Command{Use: "run"}
	var cfg bootstrap.Config
	var dbCfg shared.DatabaseConfig
	bootstrap.RegisterFlags(cmd, &cfg, &dbCfg)
	c.Assert(cmd.ParseFlags(nil), qt.IsNil)

	c.Assert(cfg.BackupSigningKey, qt.Equals, envKey)
}
