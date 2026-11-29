package deletecmd

import (
	"context"
	"fmt"
	"strings"

	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/internal/command"
	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/internal/defaults"
	"go.5x5.cz/inventario/internal/filekit"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/admin"
)

// Command represents the user delete command
type Command struct {
	command.Base

	config Config
}

// New creates the user delete command
func New(dbConfig *shared.DatabaseConfig) *Command {
	c := &Command{}

	// Load default configuration from struct tags
	shared.TryReadSection("users.delete", &c.config)

	c.Base = command.NewBase(&cobra.Command{
		Use:   "delete <id-or-email>",
		Short: "Delete a user",
		Long: `Delete a user with confirmation prompts and impact assessment.

This command deletes a user and associated data. It shows user details
and requires confirmation unless --force is used.

WARNING: This operation is irreversible and will delete the user account
and any associated personal data, the profile photo included. The photo is
deleted from --upload-location, which must be the one the server uses.

SAFETY FEATURES:
  • User details display before deletion
  • Confirmation prompts (unless --force is used)
  • Dry-run support to preview deletion

Examples:
  # Delete user with confirmation
  inventario users delete admin@acme.com

  # Preview deletion
  inventario users delete admin@acme.com --dry-run

  # Force deletion without confirmation
  inventario users delete admin@acme.com --force

  # Delete by ID
  inventario users delete 550e8400-e29b-41d4-a716-446655440000

  # Delete a user whose photo is kept in S3
  inventario users delete admin@acme.com --upload-location=s3://bucket`,
		Args: cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			return c.deleteUser(&c.config, dbConfig, args[0])
		},
	})

	c.registerFlags()

	return c
}

func (c *Command) registerFlags() {
	// Dry run flag
	shared.RegisterDryRunFlag(c.Cmd(), &c.config.DryRun)

	// Delete options
	c.Cmd().Flags().BoolVar(&c.config.Force, "force", c.config.Force, "Skip confirmation prompts")
	c.Cmd().Flags().StringVar(&c.config.UploadLocation, "upload-location", c.config.UploadLocation,
		"Object-store location of uploaded files; the user's profile photo is deleted there (defaults to the configured upload location)")
}

// deleteUser handles the user deletion process
func (c *Command) deleteUser(cfg *Config, dbConfig *shared.DatabaseConfig, idOrEmail string) error {
	out := c.Cmd().OutOrStdout()

	// Validate database configuration
	if err := dbConfig.Validate(); err != nil {
		return fmt.Errorf("database configuration error: %w", err)
	}

	// Check if this is a memory database and reject it
	if strings.HasPrefix(dbConfig.DBDSN, "memory://") {
		return fmt.Errorf("user deletion is not supported for memory databases as they don't provide persistence. Please use a PostgreSQL database")
	}

	// Validate input
	if strings.TrimSpace(idOrEmail) == "" {
		return fmt.Errorf("user ID or email is required")
	}

	fmt.Fprintln(out, "=== DELETE USER ===")
	fmt.Fprintf(out, "Database: %s\n", shared.RedactDSN(dbConfig.DBDSN))
	fmt.Fprintf(out, "Target: %s\n", idOrEmail)
	if cfg.DryRun {
		fmt.Fprintln(out, "Mode: DRY RUN (no changes will be made)")
	} else {
		fmt.Fprintln(out, "Mode: LIVE DELETION")
	}
	fmt.Fprintln(out)

	// Create admin service
	adminService, err := admin.NewService(dbConfig)
	if err != nil {
		return err
	}
	defer func() {
		if closeErr := adminService.Close(); closeErr != nil {
			fmt.Fprintf(out, "Warning: failed to close admin service: %v\n", closeErr)
		}
	}()

	// Find the user to delete
	user, err := adminService.GetUser(context.Background(), idOrEmail)
	if err != nil {
		return fmt.Errorf("failed to find user: %w", err)
	}

	// Get tenant information
	tenant, err := adminService.GetTenant(context.Background(), user.TenantID)
	if err != nil {
		return fmt.Errorf("failed to get tenant information: %w", err)
	}

	// Show user information
	fmt.Fprintf(out, "Found user: %s (%s)\n", user.Name, user.Email)
	fmt.Fprintf(out, "Active: %t\n", user.IsActive)
	fmt.Fprintf(out, "Tenant: %s (%s)\n", tenant.Name, tenant.Slug)
	if !user.CreatedAt.IsZero() {
		fmt.Fprintf(out, "Created: %s\n", user.CreatedAt.Format("2006-01-02 15:04:05"))
	}
	if user.LastLoginAt != nil {
		fmt.Fprintf(out, "Last Login: %s\n", user.LastLoginAt.Format("2006-01-02 15:04:05"))
	} else {
		fmt.Fprintln(out, "Last Login: <never>")
	}
	fmt.Fprintln(out)

	fmt.Fprintln(out, "DELETION IMPACT:")
	fmt.Fprintf(out, "  • User account will be permanently removed\n")
	fmt.Fprintf(out, "  • All user data will be deleted\n")
	fmt.Fprintf(out, "  • This operation cannot be undone\n\n")

	if cfg.DryRun {
		fmt.Fprintln(out, "💡 This is a dry run. To perform the actual deletion, run the command without --dry-run")
		return nil
	}

	// Confirmation prompt (unless forced)
	if !cfg.Force {
		if !c.confirmDeletion(user) {
			fmt.Fprintln(out, "Deletion cancelled.")
			return nil
		}
	}

	// Delete the user via service, and their profile photo with them.
	uploadLocation := strings.TrimSpace(cfg.UploadLocation)
	if uploadLocation == "" {
		uploadLocation = defaults.GetUploadLocation()
	}
	adminService.SetAvatarService(services.NewAvatarService(adminService.FactorySet(), filekit.NormalizeFileURL(uploadLocation)))
	err = adminService.DeleteUser(context.Background(), idOrEmail)
	if err != nil {
		return fmt.Errorf("failed to delete user: %w", err)
	}

	fmt.Fprintln(out, "✅ User deleted successfully!")
	fmt.Fprintf(out, "Deleted user: %s (%s)\n", user.Name, user.Email)

	return nil
}

// confirmDeletion prompts for deletion confirmation
func (c *Command) confirmDeletion(user *models.User) bool {
	out := c.Cmd().OutOrStdout()
	in := c.Cmd().InOrStdin()

	fmt.Fprintf(out, "⚠️  Are you sure you want to delete user '%s' (%s)? [y/N]: ", user.Name, user.Email)

	var response string
	fmt.Fscanln(in, &response)

	response = strings.ToLower(strings.TrimSpace(response))
	if response == "y" || response == "yes" {
		// Double confirmation for safety
		fmt.Fprintf(out, "⚠️  This will permanently delete the user account. Type '%s' to confirm: ", user.Email)

		var confirmation string
		fmt.Fscanln(in, &confirmation)

		return confirmation == user.Email
	}

	return false
}
