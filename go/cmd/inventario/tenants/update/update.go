package update

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"strings"

	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/internal/command"
	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/cmd/inventario/shared/tokenblacklist"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services/admin"
)

// Command represents the tenant update command
type Command struct {
	command.Base

	config    Config
	blacklist tokenblacklist.Config
}

// New creates a new tenant update command
func New(dbConfig *shared.DatabaseConfig) *Command {
	c := &Command{}

	// Load default configuration from struct tags
	shared.TryReadSection("tenants.update", &c.config)
	tokenblacklist.ReadConfig(&c.blacklist)

	c.Base = command.NewBase(&cobra.Command{
		Use:   "update <tenant-id-or-slug>",
		Short: "Update an existing tenant",
		Long: `Update an existing tenant in the system.

This command allows you to update tenant information such as name, slug, domain, 
status, and settings. Only the fields you pass are written, so a change made
to any other field in the meantime, in the back office or by another command,
stays.

--settings takes a JSON object and writes the keys it names, one by one: a
key set to null is removed, and a key it does not name keeps its value, so
'{}' writes nothing. The ai_vision key holds the AI scan settings, which are
edited in the back office with their own guard against overwriting a
concurrent change; the command refuses settings that name it. The keys are
written before the other fields, so an update that fails part way, for
example on a slug another tenant took meanwhile, can leave keys written.

A status other than active ends the sessions of every user in the tenant, as
a suspension in the back office does: their refresh tokens and personal API
tokens are revoked, and their requests are refused while the tenant is not
active. When the server keeps its token blacklist in Redis
(--token-blacklist-redis-url, which defaults to the server's own setting), the
access tokens they hold are stamped there too, so they stay refused if the
tenant is made active again before they expire. Without one, the server's
blacklist is in its own memory, which the command cannot reach.

Examples:
  # Interactive mode
  inventario tenants update acme

  # With flags
  inventario tenants update acme --name="Acme Corporation" --status=active

  # Dry run to preview changes
  inventario tenants update acme --name="New Name" --dry-run`,
		Args: cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			return c.updateTenant(&c.config, dbConfig, args[0])
		},
	})

	c.registerFlags()

	return c
}

func (c *Command) registerFlags() {
	shared.RegisterDryRunFlag(c.Cmd(), &c.config.DryRun)

	c.Cmd().Flags().StringVar(&c.config.Name, "name", c.config.Name, "New tenant name")
	c.Cmd().Flags().StringVar(&c.config.Slug, "slug", c.config.Slug, "New tenant slug")
	c.Cmd().Flags().StringVar(&c.config.Domain, "domain", c.config.Domain, "New tenant domain; an empty value (--domain=) removes the domain")
	c.Cmd().Flags().StringVar(&c.config.Status, "status", c.config.Status, "New tenant status (active, suspended, inactive)")
	c.Cmd().Flags().StringVar(&c.config.Settings, "settings", c.config.Settings, "Tenant settings keys to write, as a JSON object (null removes a key)")
	c.Cmd().Flags().StringVar(&c.config.RegistrationMode, "registration-mode", c.config.RegistrationMode, "Registration mode (open, approval, closed)")
	c.Cmd().Flags().BoolVar(&c.config.Interactive, "interactive", c.config.Interactive, "Prompt for each field")
	tokenblacklist.RegisterFlag(c.Cmd(), &c.blacklist)
}

// updateTenant handles the tenant update process
func (c *Command) updateTenant(cfg *Config, dbConfig *shared.DatabaseConfig, idOrSlug string) error {
	out := c.Cmd().OutOrStdout()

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

	fmt.Fprintln(out, "=== UPDATE TENANT ===")
	fmt.Fprintf(out, "Target: %s\n", idOrSlug)
	if cfg.DryRun {
		fmt.Fprintln(out, "Mode: DRY RUN (no changes will be made)")
	} else {
		fmt.Fprintln(out, "Mode: LIVE UPDATE")
	}
	fmt.Fprintln(out)

	// Find the tenant to update
	originalTenant, err := adminService.GetTenant(context.Background(), idOrSlug)
	if err != nil {
		return fmt.Errorf("failed to find tenant: %w", err)
	}

	fmt.Fprintf(out, "Found tenant: %s (%s)\n\n", originalTenant.Name, originalTenant.Slug)

	// Collect updates and convert to service request
	updateReq, hasChanges, err := c.collectUpdateRequest(cfg, originalTenant)
	if err != nil {
		return fmt.Errorf("failed to collect updates: %w", err)
	}

	if !hasChanges {
		fmt.Fprintln(out, "No changes specified.")
		return nil
	}

	if cfg.DryRun {
		// Show what would be updated
		fmt.Fprintln(out, "Would update tenant with:")
		c.printUpdateRequest(updateReq)
		fmt.Fprintln(out, "\n💡 To perform the actual update, run the command without --dry-run")
		return nil
	}

	var unstamped error
	if updateReq.Status != nil && *updateReq.Status != models.TenantStatusActive {
		_, closeBlacklist, err := tokenblacklist.Connect(context.Background(), c.blacklist, adminService, c.Cmd().ErrOrStderr())
		if err != nil {
			fmt.Fprintln(out, tokenblacklist.Unreachable(err))
			unstamped = err
		}
		defer func() {
			if closeErr := closeBlacklist(); closeErr != nil {
				fmt.Fprintf(out, "Warning: failed to close the token blacklist connection: %v\n", closeErr)
			}
		}()
	}

	// Update the tenant via service
	finalTenant, err := adminService.UpdateTenant(context.Background(), idOrSlug, *updateReq)
	if errors.Is(err, admin.ErrTenantSessionsNotEnded) {
		// The update is saved; only ending some sessions failed. The tenant's
		// users are refused anyway while it is not active.
		fmt.Fprintln(out, "Tenant updated, but ending the sessions of some of its users failed.")
		fmt.Fprintln(out, "Their requests are refused while the tenant is not active. Run the command again, or suspend the tenant in the back office, to end the remaining sessions.")
		c.printTenantInfo(finalTenant)
		return fmt.Errorf("tenant updated, but ending its sessions failed: %w", err)
	}
	if err != nil {
		return fmt.Errorf("failed to update tenant: %w", err)
	}

	fmt.Fprintln(out, "✅ Tenant updated successfully!")
	c.printTenantInfo(finalTenant)

	if unstamped != nil {
		return tokenblacklist.NotStamped(unstamped)
	}
	return nil
}

// collectUpdateRequest collects updates and converts to service request
func (c *Command) collectUpdateRequest(cfg *Config, original *models.Tenant) (*admin.TenantUpdateRequest, bool, error) {
	req := &admin.TenantUpdateRequest{}
	hasChanges := false

	// Update name
	if changed, err := c.updateName(cfg, original, req); err != nil {
		return nil, false, err
	} else if changed {
		hasChanges = true
	}

	// Update slug
	if changed, err := c.updateSlug(cfg, original, req); err != nil {
		return nil, false, err
	} else if changed {
		hasChanges = true
	}

	// Update domain
	if changed, err := c.updateDomain(cfg, original, req); err != nil {
		return nil, false, err
	} else if changed {
		hasChanges = true
	}

	// Update status
	if changed, err := c.updateStatus(cfg, original, req); err != nil {
		return nil, false, err
	} else if changed {
		hasChanges = true
	}

	// Update settings
	if changed, err := c.updateSettings(cfg, req); err != nil {
		return nil, false, err
	} else if changed {
		hasChanges = true
	}

	// Update registration mode
	if changed, err := c.updateRegistrationMode(cfg, original, req); err != nil {
		return nil, false, err
	} else if changed {
		hasChanges = true
	}

	return req, hasChanges, nil
}

// updateRegistrationMode handles registration_mode field updates.
func (c *Command) updateRegistrationMode(cfg *Config, original *models.Tenant, req *admin.TenantUpdateRequest) (bool, error) {
	if cfg.RegistrationMode == "" {
		return false, nil
	}
	mode := models.RegistrationMode(cfg.RegistrationMode)
	if err := mode.Validate(); err != nil {
		return false, fmt.Errorf("invalid registration mode %q: %w", cfg.RegistrationMode, err)
	}
	if mode == original.RegistrationMode {
		return false, nil
	}
	req.RegistrationMode = &mode
	return true, nil
}

// updateName handles name field updates
func (c *Command) updateName(cfg *Config, original *models.Tenant, req *admin.TenantUpdateRequest) (bool, error) {
	if cfg.Name != "" && cfg.Name != original.Name {
		req.Name = &cfg.Name
		return true, nil
	}
	if cfg.Interactive {
		name, err := c.promptForUpdate("Name", original.Name, cfg.Name)
		if err != nil {
			return false, err
		}
		if name != "" && name != original.Name {
			req.Name = &name
			return true, nil
		}
	}
	return false, nil
}

// updateSlug handles slug field updates
func (c *Command) updateSlug(cfg *Config, original *models.Tenant, req *admin.TenantUpdateRequest) (bool, error) {
	if cfg.Slug != "" && cfg.Slug != original.Slug {
		req.Slug = &cfg.Slug
		return true, nil
	}
	if cfg.Interactive {
		slug, err := c.promptForUpdate("Slug", original.Slug, cfg.Slug)
		if err != nil {
			return false, err
		}
		if slug != "" && slug != original.Slug {
			req.Slug = &slug
			return true, nil
		}
	}
	return false, nil
}

// updateDomain handles domain field updates
func (c *Command) updateDomain(cfg *Config, original *models.Tenant, req *admin.TenantUpdateRequest) (bool, error) {
	originalDomain := ""
	if original.Domain != nil {
		originalDomain = *original.Domain
	}
	// An empty --domain is a request to remove the domain, which an unset
	// flag is not.
	domainGiven := cfg.Domain != "" || c.Cmd().Flags().Changed("domain")
	if domainGiven && cfg.Domain != originalDomain {
		req.Domain = &cfg.Domain
		return true, nil
	}
	if cfg.Interactive {
		domain, err := c.promptForUpdate("Domain", originalDomain, cfg.Domain)
		if err != nil {
			return false, err
		}
		if domain != originalDomain {
			req.Domain = &domain
			return true, nil
		}
	}
	return false, nil
}

// updateStatus handles status field updates
func (c *Command) updateStatus(cfg *Config, original *models.Tenant, req *admin.TenantUpdateRequest) (bool, error) {
	// A status is sent even when it equals the one read, as the back
	// office's Suspend does: it is written again, and a status other than
	// active ends the sessions again.
	if cfg.Status != "" {
		status := models.TenantStatus(cfg.Status)
		req.Status = &status
		return true, nil
	}
	return false, nil
}

// updateSettings handles settings field updates
func (c *Command) updateSettings(cfg *Config, req *admin.TenantUpdateRequest) (bool, error) {
	if cfg.Settings != "" {
		var settings map[string]any
		if err := json.Unmarshal([]byte(cfg.Settings), &settings); err != nil {
			return false, fmt.Errorf("invalid settings JSON: %w", err)
		}
		if err := admin.CheckTenantSettingsKeys(settings); err != nil {
			return false, fmt.Errorf("invalid settings: %w (edit the AI scan settings in the back office)", err)
		}
		req.Settings = settings
		return true, nil
	}
	return false, nil
}

// printUpdateRequest prints what would be updated in dry run mode
func (c *Command) printUpdateRequest(req *admin.TenantUpdateRequest) {
	out := c.Cmd().OutOrStdout()

	if req.Name != nil {
		fmt.Fprintf(out, "  Name:     %s\n", *req.Name)
	}
	if req.Slug != nil {
		fmt.Fprintf(out, "  Slug:     %s\n", *req.Slug)
	}
	if req.Domain != nil {
		domain := *req.Domain
		if domain == "" {
			domain = "(none)"
		}
		fmt.Fprintf(out, "  Domain:   %s\n", domain)
	}
	if req.Status != nil {
		fmt.Fprintf(out, "  Status:   %s\n", *req.Status)
	}
	if req.RegistrationMode != nil {
		fmt.Fprintf(out, "  RegMode:  %s\n", *req.RegistrationMode)
	}
	if req.Settings != nil {
		settingsJSON, _ := json.MarshalIndent(req.Settings, "  ", "  ")
		fmt.Fprintf(out, "  Settings: %s\n", settingsJSON)
	}
}

// promptForUpdate prompts for a field update
func (c *Command) promptForUpdate(fieldName, currentValue, flagValue string) (string, error) {
	if flagValue != "" {
		return flagValue, nil
	}

	out := c.Cmd().OutOrStdout()
	fmt.Fprintf(out, "%s [%s]: ", fieldName, currentValue)

	// Use bufio.Scanner to read the entire line including spaces
	scanner := bufio.NewScanner(os.Stdin)
	if !scanner.Scan() {
		if err := scanner.Err(); err != nil {
			return "", fmt.Errorf("failed to read input: %w", err)
		}
		// EOF or no input - return current value
		return currentValue, nil
	}

	input := strings.TrimSpace(scanner.Text())
	if input == "" {
		return currentValue, nil
	}

	return input, nil
}

// printTenantInfo prints tenant information in a formatted way
func (c *Command) printTenantInfo(tenant *models.Tenant) {
	out := c.Cmd().OutOrStdout()

	fmt.Fprintf(out, "  ID:       %s\n", tenant.ID)
	fmt.Fprintf(out, "  Name:     %s\n", tenant.Name)
	fmt.Fprintf(out, "  Slug:     %s\n", tenant.Slug)
	if tenant.Domain != nil && *tenant.Domain != "" {
		fmt.Fprintf(out, "  Domain:   %s\n", *tenant.Domain)
	}
	fmt.Fprintf(out, "  Status:   %s\n", tenant.Status)
	fmt.Fprintf(out, "  RegMode:  %s\n", tenant.RegistrationMode)
	if len(tenant.Settings) > 0 {
		settingsJSON, _ := json.MarshalIndent(tenant.Settings, "  ", "  ")
		fmt.Fprintf(out, "  Settings: %s\n", settingsJSON)
	}
}
