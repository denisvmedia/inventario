package shared

import (
	"net/url"
	"regexp"
	"strings"

	"github.com/spf13/cobra"
	"github.com/spf13/pflag"
)

// HiddenDefault replaces the default of a secret flag in --help.
const HiddenDefault = "(hidden)"

// secretFlagName matches the flags whose value is a secret: passwords,
// secrets, API keys, signing keys and tokens.
var secretFlagName = regexp.MustCompile(`(^|-)(password|secret|api-key|signing-key|state-key|verify-key|token)$`)

// keyValuePassword matches the password of a key=value DSN
// ("host=db user=app password=...").
var keyValuePassword = regexp.MustCompile(`(?i)(password=)('[^']*'|\S+)`)

// RedactSecretDefaults hides secrets in the defaults that --help prints for
// cmd and all its subcommands. A flag's default is the value the command
// read from the environment or the config file, so without this, --help in
// a container prints the database password, the JWT secret or an API key.
// A URL keeps everything but its password; a secret flag shows
// HiddenDefault. Only the help text changes: the flags keep their values.
// Call it after every subcommand is added.
func RedactSecretDefaults(cmd *cobra.Command) {
	redact := func(f *pflag.Flag) {
		f.DefValue = RedactedDefault(f.Name, f.DefValue)
	}
	cmd.PersistentFlags().VisitAll(redact)
	cmd.Flags().VisitAll(redact)
	for _, sub := range cmd.Commands() {
		RedactSecretDefaults(sub)
	}
}

// RedactedDefault is the default --help shows for the flag name with the
// default value.
func RedactedDefault(name, value string) string {
	if value == "" {
		return value
	}
	if u, err := url.Parse(value); err == nil && u.User != nil {
		if _, has := u.User.Password(); has {
			return u.Redacted()
		}
	}
	if strings.Contains(strings.ToLower(value), "password=") {
		value = keyValuePassword.ReplaceAllString(value, "${1}xxxxx")
	}
	if secretFlagName.MatchString(name) {
		return HiddenDefault
	}
	return value
}
