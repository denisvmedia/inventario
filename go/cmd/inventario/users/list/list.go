package list

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"text/tabwriter"

	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/internal/command"
	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services/admin"
)

// Command represents the user list command
type Command struct {
	command.Base

	config Config
}

// New creates the user list command
func New(dbConfig *shared.DatabaseConfig) *Command {
	c := &Command{}

	// Load default configuration from struct tags
	shared.TryReadSection("users.list", &c.config)

	c.Base = command.NewBase(&cobra.Command{
		Use:   "list",
		Short: "List users",
		Long: `List users with filtering and pagination options.

This command displays users in a table format by default, with options for
filtering by tenant, active status, and searching by email or name. The
AWAITS EMAIL CONFIRMATION column marks an inactive account that becomes active
when its owner confirms the email address.

FILTERING:
  • Tenant: Filter by tenant ID or slug
  • Active: Filter by active status (true, false)
  • Search: Search by email or name (case-insensitive)

PAGINATION:
  • Limit: Maximum number of users to display (default: 50)
  • Offset: Number of users to skip (default: 0)

OUTPUT FORMATS:
  • table: Human-readable table format (default)
  • json: JSON format for scripting

Examples:
  # List all users
  inventario users list

  # List users in specific tenant
  inventario users list --tenant=acme

  # List active users only
  inventario users list --active=true

  # Search for users containing "john"
  inventario users list --search=john

  # Combine filters
  inventario users list --tenant=acme --active=true

  # Output as JSON
  inventario users list --output=json`,
		RunE: func(cmd *cobra.Command, args []string) error {
			return c.listUsers(&c.config, dbConfig)
		},
	})

	c.registerFlags()

	return c
}

func (c *Command) registerFlags() {
	// Filtering flags
	c.Cmd().Flags().StringVar(&c.config.Tenant, "tenant", c.config.Tenant, "Filter by tenant ID or slug")
	c.Cmd().Flags().StringVar(&c.config.Active, "active", c.config.Active, "Filter by active status (true, false)")
	c.Cmd().Flags().StringVar(&c.config.Search, "search", c.config.Search, "Search by email or name")

	// Pagination flags
	c.Cmd().Flags().IntVar(&c.config.Limit, "limit", c.config.Limit, "Maximum number of users to display")
	c.Cmd().Flags().IntVar(&c.config.Offset, "offset", c.config.Offset, "Number of users to skip")

	// Output flags
	c.Cmd().Flags().StringVarP(&c.config.Output, "output", "o", c.config.Output, "Output format (table, json)")
}

// listUsers handles the user listing process
func (c *Command) listUsers(cfg *Config, dbConfig *shared.DatabaseConfig) error {
	// Validate database configuration
	if err := dbConfig.Validate(); err != nil {
		return fmt.Errorf("database configuration error: %w", err)
	}

	// Check if this is a memory database and reject it
	if strings.HasPrefix(dbConfig.DBDSN, "memory://") {
		return fmt.Errorf("user listing is not supported for memory databases as they don't provide persistence. Please use a PostgreSQL database")
	}

	// Validate output format
	if cfg.Output != "table" && cfg.Output != "json" {
		return fmt.Errorf("invalid output format '%s'. Supported formats: table, json", cfg.Output)
	}

	// Validate filters
	if err := c.validateFilters(cfg); err != nil {
		return err
	}

	// Create admin service
	adminService, err := admin.NewService(dbConfig)
	if err != nil {
		return err
	}
	defer func() {
		if closeErr := adminService.Close(); closeErr != nil {
			fmt.Printf("Warning: failed to close admin service: %v\n", closeErr)
		}
	}()

	// Build service request
	listReq := admin.UserListRequest{
		TenantID: cfg.Tenant,
		Search:   cfg.Search,
		Limit:    cfg.Limit,
		Offset:   cfg.Offset,
	}
	if cfg.Active != "" {
		active := cfg.Active == "true"
		listReq.Active = &active
	}

	// Get users via service
	response, err := adminService.ListUsers(context.Background(), listReq)
	if err != nil {
		return fmt.Errorf("failed to list users: %w", err)
	}

	// Build tenant map for display
	tenantMap, err := c.buildTenantMap(adminService, response.Users)
	if err != nil {
		return fmt.Errorf("failed to get tenant information: %w", err)
	}

	// Output results
	switch cfg.Output {
	case "json":
		return c.outputJSON(response.Users, response.TotalCount, cfg, tenantMap)
	case "table":
		return c.outputTable(response.Users, response.TotalCount, cfg, tenantMap)
	default:
		return fmt.Errorf("unsupported output format: %s", cfg.Output)
	}
}

// validateFilters validates filter parameters
func (c *Command) validateFilters(cfg *Config) error {
	// Validate active filter
	if cfg.Active != "" {
		if cfg.Active != "true" && cfg.Active != "false" {
			return fmt.Errorf("invalid active value '%s'. Valid values: true, false", cfg.Active)
		}
	}

	// Validate pagination
	if cfg.Limit < 1 {
		return fmt.Errorf("limit must be at least 1")
	}
	if cfg.Offset < 0 {
		return fmt.Errorf("offset must be non-negative")
	}

	return nil
}

// outputJSON outputs users in JSON format
func (c *Command) outputJSON(users []*models.User, totalCount int, cfg *Config, tenantMap map[string]*models.Tenant) error {
	// Each user is its own JSON object plus "tenant" and
	// "awaits_email_confirmation". models.User has its own MarshalJSON, so a
	// struct that embeds it would marshal as the user alone and drop the
	// added keys; the user's keys go through a map instead.
	enhancedUsers := make([]map[string]any, 0, len(users))
	for _, user := range users {
		raw, err := json.Marshal(user)
		if err != nil {
			return fmt.Errorf("failed to encode user %s: %w", user.ID, err)
		}
		var entry map[string]any
		if err := json.Unmarshal(raw, &entry); err != nil {
			return fmt.Errorf("failed to encode user %s: %w", user.ID, err)
		}
		entry["tenant"] = tenantMap[user.TenantID]
		entry["awaits_email_confirmation"] = user.AwaitsEmailConfirmation()
		enhancedUsers = append(enhancedUsers, entry)
	}

	output := map[string]any{
		"users":       enhancedUsers,
		"total_count": totalCount,
		"limit":       cfg.Limit,
		"offset":      cfg.Offset,
	}

	encoder := json.NewEncoder(c.Cmd().OutOrStdout())
	encoder.SetIndent("", "  ")
	return encoder.Encode(output)
}

// outputTable outputs users in table format
func (c *Command) outputTable(users []*models.User, totalCount int, cfg *Config, tenantMap map[string]*models.Tenant) error {
	out := c.Cmd().OutOrStdout()

	if len(users) == 0 {
		fmt.Fprintln(out, "No users found.")
		return nil
	}

	// Create table writer
	w := tabwriter.NewWriter(out, 0, 0, 2, ' ', 0)

	// Print header
	fmt.Fprintln(w, "ID\tEMAIL\tNAME\tACTIVE\tAWAITS EMAIL CONFIRMATION\tTENANT\tCREATED")

	// Print users
	for _, user := range users {
		tenant := tenantMap[user.TenantID]
		tenantName := tenant.Name
		if tenant.Slug != "<unknown>" {
			tenantName = fmt.Sprintf("%s (%s)", tenant.Name, tenant.Slug)
		}

		fmt.Fprintf(w, "%s\t%s\t%s\t%t\t%t\t%s\t%s\n",
			user.ID,
			user.Email,
			user.Name,
			user.IsActive,
			user.AwaitsEmailConfirmation(),
			tenantName,
			shared.FormatTime(user.CreatedAt, "2006-01-02 15:04"),
		)
	}

	// Flush table
	w.Flush()

	// Print pagination info
	fmt.Fprintf(out, "\nShowing %d of %d users", len(users), totalCount)
	if cfg.Offset > 0 || cfg.Offset+len(users) < totalCount {
		fmt.Fprintf(out, " (offset: %d, limit: %d)", cfg.Offset, cfg.Limit)
	}
	fmt.Fprintln(out)

	return nil
}

// buildTenantMap builds a map of tenant information for display
func (c *Command) buildTenantMap(adminService *admin.Service, users []*models.User) (map[string]*models.Tenant, error) {
	tenantMap := make(map[string]*models.Tenant)

	for _, user := range users {
		if _, exists := tenantMap[user.TenantID]; !exists {
			tenant, err := adminService.GetTenant(context.Background(), user.TenantID)
			if err != nil {
				// If we can't get tenant info, create a placeholder
				placeholder := &models.Tenant{
					Name: "<unknown>",
					Slug: "<unknown>",
				}
				placeholder.SetID(user.TenantID)
				tenantMap[user.TenantID] = placeholder
			} else {
				tenantMap[user.TenantID] = tenant
			}
		}
	}

	return tenantMap, nil
}
