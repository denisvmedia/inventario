// Package setup implements `inventario backoffice mfa setup`.
//
// Generates a fresh TOTP secret + 10 backup codes for a back-office
// user, persists the encrypted secret + hashed codes, and stamps
// EnabledAt=now so the row is immediately usable for sign-in. The
// secret + provisioning URL + plaintext backup codes are printed to
// stdout ONCE — the operator is responsible for handing them to the
// back-office user via a secure channel (the CLI does not email them).
// With --force over an enabled enrollment it also ends the user's
// back-office sessions.
package setup

import (
	"context"
	"errors"
	"fmt"
	"strings"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/internal/command"
	"go.5x5.cz/inventario/cmd/inventario/backoffice/mfa/internal"
	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/cmd/inventario/shared/tokenblacklist"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/backoffice"
)

// Config carries the setup command's flags.
type Config struct {
	Email     string `yaml:"email" env:"EMAIL"`
	JWTSecret string `yaml:"jwt_secret" env:"JWT_SECRET"`
	Force     bool   `yaml:"force" env:"FORCE"`
}

// Command is the cobra wrapper around `backoffice mfa setup`.
type Command struct {
	command.Base

	config    Config
	blacklist tokenblacklist.Config
}

// New constructs the command with the supplied database config.
func New(dbConfig *shared.DatabaseConfig) *Command {
	c := &Command{}

	shared.TryReadSection("backoffice.mfa.setup", &c.config)
	tokenblacklist.ReadConfig(&c.blacklist)

	c.Base = command.NewBase(&cobra.Command{
		Use:   "setup",
		Short: "Enrol a back-office user in MFA",
		Long: `Generate a fresh TOTP secret + 10 backup codes for a back-office user.

The TOTP secret + otpauth:// provisioning URL + backup codes are
printed ONCE to stdout. The operator is responsible for handing them
to the back-office user via a secure channel.

The TOTP secret is encrypted at rest using an HKDF-derived subkey of
the supplied --jwt-secret. The CLI MUST be invoked with the same JWT
secret the server is configured with; otherwise the encrypted row is
undecryptable when the user attempts to sign in.

If the user already has an enabled enrollment, the command refuses
unless --force is passed (in which case it overwrites the row,
invalidating any previously-issued QR / backup codes, and signs the user
out of the back office everywhere: their back-office refresh tokens are
revoked). When the server keeps its token blacklist in Redis
(--token-blacklist-redis-url, which defaults to the server's own setting),
the back-office access tokens they hold are refused at once too. Without
one, the server's blacklist is in its own memory, which the command cannot
reach, and an access token the user already holds keeps working until it
expires, at most 15 minutes.

Examples:
  inventario backoffice mfa setup --email admin@example.com
  inventario backoffice mfa setup --email admin@example.com --force
  INVENTARIO_BACKOFFICE_MFA_JWT_SECRET=... inventario backoffice mfa setup --email a@example.com

Without --jwt-secret, the secret comes from INVENTARIO_BACKOFFICE_MFA_JWT_SECRET,
then from INVENTARIO_RUN_JWT_SECRET, the server's, so inside the server's
container the command needs no secret at all.`,
		Args: cobra.NoArgs,
		RunE: func(_ *cobra.Command, _ []string) error {
			return c.run(&c.config, dbConfig)
		},
	})

	c.registerFlags()

	return c
}

func (c *Command) registerFlags() {
	c.Cmd().Flags().StringVar(&c.config.Email, "email", c.config.Email, "Back-office user email (required)")
	c.Cmd().Flags().StringVar(&c.config.JWTSecret, "jwt-secret", c.config.JWTSecret, "JWT secret (same one the server uses; 32+ bytes plain or 64+ hex chars)")
	c.Cmd().Flags().BoolVar(&c.config.Force, "force", c.config.Force, "Overwrite an existing enrollment and end the user's back-office sessions")
	tokenblacklist.RegisterFlag(c.Cmd(), &c.blacklist)
}

func (c *Command) run(cfg *Config, dbConfig *shared.DatabaseConfig) error {
	out := c.Cmd().OutOrStdout()

	if err := dbConfig.Validate(); err != nil {
		return errxtrace.Wrap("database configuration error", err)
	}

	email := strings.TrimSpace(cfg.Email)
	if email == "" {
		return errors.New("--email is required")
	}
	secret, err := internal.ResolveJWTSecret(cfg.JWTSecret)
	if err != nil {
		return err
	}
	mfaSvc, err := services.NewMFAService(secret)
	if err != nil {
		return errxtrace.Wrap("failed to construct MFA service", err)
	}

	svc, err := backoffice.NewService(dbConfig)
	if err != nil {
		return err
	}
	defer func() {
		if closeErr := svc.Close(); closeErr != nil {
			fmt.Fprintf(out, "Warning: failed to close backoffice service: %v\n", closeErr)
		}
	}()

	// Only a forced setup can replace an enrollment and end sessions.
	var (
		blacklisted bool
		unstamped   error
	)
	if cfg.Force {
		var closeBlacklist func() error
		blacklisted, closeBlacklist, unstamped = tokenblacklist.Connect(context.Background(), c.blacklist, svc, c.Cmd().ErrOrStderr())
		defer func() {
			if closeErr := closeBlacklist(); closeErr != nil {
				fmt.Fprintf(out, "Warning: failed to close the token blacklist connection: %v\n", closeErr)
			}
		}()
	}

	result, err := svc.SetupMFA(c.Cmd().Context(), mfaSvc, backoffice.MFASetupRequest{
		Email: email,
		Force: cfg.Force,
	})
	if result == nil {
		if errors.Is(err, backoffice.ErrMFAAlreadyEnabled) {
			return fmt.Errorf("back-office user %s already has MFA enabled; pass --force to re-enrol (this invalidates any previously-issued QR / backup codes)", email)
		}
		return errxtrace.Wrap("failed to set up MFA", err)
	}

	fmt.Fprintf(out, "✅ MFA enrolled for back-office user %s (%s)\n", result.User.Name, result.User.Email)
	fmt.Fprintln(out, "")
	fmt.Fprintln(out, "🔑 TOTP SECRET (enter manually if QR scan fails — shown ONCE):")
	fmt.Fprintln(out, "")
	fmt.Fprintln(out, "    "+result.Secret)
	fmt.Fprintln(out, "")
	fmt.Fprintln(out, "📷 OTPAUTH URL (paste into a QR generator for the user — shown ONCE):")
	fmt.Fprintln(out, "")
	fmt.Fprintln(out, "    "+result.ProvisioningURL)
	fmt.Fprintln(out, "")
	fmt.Fprintln(out, "🧯 BACKUP CODES (single-use recovery — shown ONCE):")
	fmt.Fprintln(out, "")
	for _, code := range result.BackupCodes {
		fmt.Fprintln(out, "    "+code)
	}
	fmt.Fprintln(out, "")
	fmt.Fprintln(out, "Hand the above to the back-office user via a secure channel.")
	fmt.Fprintln(out, "They will be prompted for a TOTP code on every back-office sign-in.")
	if !result.Replaced {
		return err
	}
	fmt.Fprintln(out, "")
	if unstamped != nil {
		fmt.Fprintln(out, tokenblacklist.Unreachable(unstamped))
	}
	if err != nil {
		// The enrollment above is stored; only ending the sessions failed.
		// Running setup --force again would replace the enrollment.
		return errxtrace.Wrap("MFA was set up, but the user's back-office sessions were not ended. "+
			"The enrollment above is valid; running setup --force again ends the sessions and replaces it, "+
			"so hand out only the last enrollment printed", err)
	}
	if blacklisted {
		fmt.Fprintln(out, internal.SessionsEndedStamped)
	} else {
		fmt.Fprintln(out, internal.SessionsEndedNotStamped)
	}
	if unstamped != nil {
		return tokenblacklist.NotStamped(unstamped)
	}
	return nil
}
