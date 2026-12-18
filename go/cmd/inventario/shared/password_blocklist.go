package shared

import (
	"fmt"
	"log/slog"

	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/internal/passwordblocklist"
)

// PasswordBlocklistFlag is the flag that names a file of more passwords the
// password rule refuses.
const PasswordBlocklistFlag = "password-blocklist-file"

// PasswordBlocklistConfig is the setting of the commands that set passwords:
// a file of passwords the password rule refuses besides its built-in list.
// Like db_dsn, it is a top-level key of the config file
// (password_blocklist_file) and a variable without a section
// (INVENTARIO_PASSWORD_BLOCKLIST_FILE).
type PasswordBlocklistConfig struct {
	File string `yaml:"password_blocklist_file" env:"PASSWORD_BLOCKLIST_FILE" mapstructure:"password_blocklist_file"`
}

const passwordBlocklistUsage = "File of passwords to refuse besides the built-in list: UTF-8, one password per line, gzip when the name ends in .gz"

// RegisterPasswordBlocklistFlags adds --password-blocklist-file to cmd, a
// command that sets passwords, reads its value from the config file and the
// environment, and makes cmd load the file before it runs, after its own
// PreRunE. A file that cannot be read stops cmd: a command that went on
// without it would accept the passwords the operator asked to refuse.
func RegisterPasswordBlocklistFlags(cmd *cobra.Command, cfg *PasswordBlocklistConfig) {
	TryReadVirtualSection(".", cfg)
	cmd.Flags().StringVar(&cfg.File, PasswordBlocklistFlag, cfg.File, passwordBlocklistUsage)
	preRun := cmd.PreRunE
	cmd.PreRunE = func(cmd *cobra.Command, args []string) error {
		if preRun != nil {
			if err := preRun(cmd, args); err != nil {
				return err
			}
		}
		return LoadPasswordBlocklist(cmd, cfg)
	}
}

// LoadPasswordBlocklist loads the file cfg names, when it names one, and
// logs how many passwords it holds.
func LoadPasswordBlocklist(cmd *cobra.Command, cfg *PasswordBlocklistConfig) error {
	if cfg.File == "" {
		return nil
	}
	n, err := passwordblocklist.LoadFile(cfg.File)
	if err != nil {
		cmd.SilenceUsage = true
		return fmt.Errorf("cannot read the password blocklist file (--%s, INVENTARIO_PASSWORD_BLOCKLIST_FILE): %w", PasswordBlocklistFlag, err)
	}
	slog.Info("Loaded the password blocklist file", "path", cfg.File, "entries", n)
	return nil
}
