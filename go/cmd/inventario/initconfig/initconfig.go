package initconfig

import (
	"bytes"
	_ "embed" // Embed the config template file
	"fmt"
	"os"
	"path/filepath"
	"text/template"

	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/internal/command"
	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/internal/defaults"
)

//go:embed data/config.yaml.tmpl
var configTemplate string

type Command struct {
	command.Base
}

func New() *Command {
	c := &Command{}

	c.Base = command.NewBase(&cobra.Command{
		Use:   "init-config",
		Short: "Initialize a configuration file from a sample template",
		Long: `Initialize a configuration file creates a sample configuration file in the
standard user config directory. This file can be used to configure the Inventario
application with your preferred settings instead of using command-line flags.

The configuration file will be created at:
  • Linux: $XDG_CONFIG_HOME/inventario/config.yaml (usually ~/.config/inventario/config.yaml)
  • macOS: ~/Library/Application Support/inventario/config.yaml
  • Windows: %AppData%\inventario\config.yaml

USAGE EXAMPLES:

  Create a new configuration file:
    inventario init-config

  The generated configuration file includes:
    • Database configuration (connection string)
    • Server settings (bind address, upload location, secrets)
    • Worker settings (concurrent export/import limits, poll intervals)
    • Thumbnail generation limits

CONFIGURATION FILE FORMAT:

  The generated config.yaml file uses YAML format and includes comments
  explaining each setting. You can modify the values to match your
  environment and preferences.

  The file has two parts:
    • db_dsn: the database connection string, a top-level key
    • run: the settings of 'inventario run'

  Keys are written with underscores, not dashes: the --upload-location flag
  is the upload_location key under run. A key written with dashes is ignored.
  A value that cannot be parsed stops every command with an error naming
  the key.

  The settings of other commands go in sections named by one top-level key
  with dots in it, such as backoffice.bootstrap; the same section written as
  nested keys (backoffice: with bootstrap: under it) is an error.

PREREQUISITES:
  • Write permissions to the user config directory
  • The config directory will be created if it doesn't exist

NOTES:
  • If a configuration file already exists, this command will fail
  • Environment variables and command-line flags override config file settings
  • The configuration file is optional - all settings have sensible defaults
  • UI settings (theme, debug info) are configured through the web interface, not this file`,
		RunE: func(cmd *cobra.Command, args []string) error {
			return c.initConfigCommand()
		},
	})

	return c
}

// RenderSampleConfig renders the config.yaml template that init-config writes,
// filled with the values in cfg. init-config passes defaults.New().
func RenderSampleConfig(cfg defaults.Config) (string, error) {
	tmpl, err := template.New("config").Parse(configTemplate)
	if err != nil {
		return "", fmt.Errorf("failed to parse config template: %w", err)
	}

	var buf bytes.Buffer
	err = tmpl.Execute(&buf, cfg)
	if err != nil {
		return "", fmt.Errorf("failed to execute config template: %w", err)
	}

	return buf.String(), nil
}

// initConfigCommand handles the init-config command. A failure is reported
// once, through the returned error that cobra prints.
func (c *Command) initConfigCommand() error {
	configFilePath := shared.GetConfigFile()
	configFileDir := filepath.Dir(configFilePath)

	// Create the inventario subdirectory
	err := os.MkdirAll(configFileDir, 0o755)
	if err != nil {
		return fmt.Errorf("failed to create config directory %s: %w", configFileDir, err)
	}

	// Check if the config file already exists (do not overwrite)
	_, err = os.Stat(configFilePath)
	switch {
	case err == nil:
		return fmt.Errorf("configuration file already exists at %s", configFilePath)
	case !os.IsNotExist(err):
		return fmt.Errorf("failed to check config file existence: %w", err)
	}

	// Generate the sample config content using shared defaults
	sampleContent, err := RenderSampleConfig(defaults.New())
	if err != nil {
		return fmt.Errorf("failed to generate sample config: %w", err)
	}

	// Write the sample config file
	err = os.WriteFile(configFilePath, []byte(sampleContent), 0o600)
	if err != nil {
		return fmt.Errorf("failed to write config file %s: %w", configFilePath, err)
	}

	// log.WithField("path", configFilePath).Info("Configuration file created successfully")
	fmt.Printf("✅ Configuration file created successfully at: %s\n", configFilePath)
	fmt.Println("\nYou can now edit this file to customize your Inventario settings.")
	fmt.Println("Environment variables and command-line flags will override these settings.")

	return nil
}
