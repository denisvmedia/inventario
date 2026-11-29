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

// Command represents the tenant delete command
type Command struct {
	command.Base

	config Config
}

// New creates the tenant delete command
func New(dbConfig *shared.DatabaseConfig) *Command {
	c := &Command{}

	// Load default configuration from struct tags
	shared.TryReadSection("tenants.delete", &c.config)

	c.Base = command.NewBase(&cobra.Command{
		Use:   "delete <id-or-slug>",
		Short: "Delete a tenant",
		Long: `Delete a tenant with confirmation prompts and impact assessment.

This command deletes a tenant and all associated data. It shows the impact
of deletion (number of users, data that will be deleted) and requires
confirmation unless --force is used.

WARNING: This operation is irreversible and will delete all tenant data
including users, files, and other associated records.

SAFETY FEATURES:
  • Impact assessment showing what will be deleted
  • Confirmation prompts (unless --force is used)
  • Dry-run support to preview deletion
  • Cascade deletion handling

Examples:
  # Delete tenant with confirmation
  inventario tenants delete acme

  # Preview deletion impact
  inventario tenants delete acme --dry-run

  # Force deletion without confirmation
  inventario tenants delete acme --force

  # Delete by ID
  inventario tenants delete 550e8400-e29b-41d4-a716-446655440000`,
		Args: cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			return c.deleteTenant(&c.config, dbConfig, args[0])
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
		"Object-store location of the tenant's uploaded files; required to remove physical blobs (defaults to the configured upload location)")
}

// deleteTenant handles the tenant deletion process
func (c *Command) deleteTenant(cfg *Config, dbConfig *shared.DatabaseConfig, idOrSlug string) error {
	out := c.Cmd().OutOrStdout()

	// Validate database configuration
	if err := dbConfig.Validate(); err != nil {
		return fmt.Errorf("database configuration error: %w", err)
	}

	// Check if this is a memory database and reject it
	if strings.HasPrefix(dbConfig.DBDSN, "memory://") {
		return fmt.Errorf("tenant deletion is not supported for memory databases as they don't provide persistence. Please use a PostgreSQL database")
	}

	// Validate input
	if strings.TrimSpace(idOrSlug) == "" {
		return fmt.Errorf("tenant ID or slug is required")
	}

	fmt.Fprintln(out, "=== DELETE TENANT ===")
	fmt.Fprintf(out, "Database: %s\n", shared.RedactDSN(dbConfig.DBDSN))
	fmt.Fprintf(out, "Target: %s\n", idOrSlug)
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

	// Wire a FileService bound to the same backend so the hard-delete also
	// removes the tenant's physical blobs (#2115). Falls back to the configured
	// default upload location when --upload-location is not given.
	uploadLocation := strings.TrimSpace(cfg.UploadLocation)
	if uploadLocation == "" {
		uploadLocation = defaults.GetUploadLocation()
	}
	// A Windows path is written `file://D:\...`, which url.Parse rejects (#251).
	uploadLocation = filekit.NormalizeFileURL(uploadLocation)
	adminService.SetFileService(services.NewFileService(adminService.FactorySet(), uploadLocation))

	// Find the tenant to delete
	tenant, err := adminService.GetTenant(context.Background(), idOrSlug)
	if err != nil {
		return fmt.Errorf("failed to find tenant: %w", err)
	}

	// Get impact assessment
	userCount, err := adminService.GetTenantUserCount(context.Background(), tenant.ID)
	if err != nil {
		return fmt.Errorf("failed to assess deletion impact: %w", err)
	}

	// Show tenant and impact information
	fmt.Fprintf(out, "Found tenant: %s (%s)\n", tenant.Name, tenant.Slug)
	if !tenant.CreatedAt.IsZero() {
		fmt.Fprintf(out, "Created: %s\n", tenant.CreatedAt.Format("2006-01-02 15:04:05"))
	}
	if tenant.Domain != nil && *tenant.Domain != "" {
		fmt.Fprintf(out, "Domain: %s\n", *tenant.Domain)
	}
	fmt.Fprintf(out, "Status: %s\n\n", tenant.Status)

	fmt.Fprintln(out, "DELETION IMPACT:")
	fmt.Fprintf(out, "  • Users: %d will be deleted\n", userCount)
	fmt.Fprintf(out, "  • All tenant data will be permanently removed\n")
	fmt.Fprintf(out, "  • This operation cannot be undone\n\n")

	if cfg.DryRun {
		fmt.Fprintln(out, "💡 This is a dry run. To perform the actual deletion, run the command without --dry-run")
		return nil
	}

	// Confirmation prompt (unless forced)
	if !cfg.Force {
		if !c.confirmDeletion(tenant) {
			fmt.Fprintln(out, "Deletion cancelled.")
			return nil
		}
	}

	// Delete the tenant via service
	err = adminService.DeleteTenant(context.Background(), idOrSlug)
	if err != nil {
		return fmt.Errorf("failed to delete tenant: %w", err)
	}

	fmt.Fprintln(out, "✅ Tenant deleted successfully!")
	fmt.Fprintf(out, "Deleted tenant: %s (%s)\n", tenant.Name, tenant.Slug)
	fmt.Fprintf(out, "Deleted %d associated users\n", userCount)

	return nil
}

// confirmDeletion prompts for deletion confirmation
func (c *Command) confirmDeletion(tenant *models.Tenant) bool {
	out := c.Cmd().OutOrStdout()
	in := c.Cmd().InOrStdin()

	fmt.Fprintf(out, "⚠️  Are you sure you want to delete tenant '%s' (%s)? [y/N]: ", tenant.Name, tenant.Slug)

	var response string
	fmt.Fscanln(in, &response)

	response = strings.ToLower(strings.TrimSpace(response))
	if response == "y" || response == "yes" {
		// Double confirmation for safety
		fmt.Fprintf(out, "⚠️  This will permanently delete ALL data for this tenant. Type '%s' to confirm: ", tenant.Slug)

		var confirmation string
		fmt.Fscanln(in, &confirmation)

		return admin.ConfirmTenantDeletion(tenant, confirmation) == nil
	}

	return false
}
