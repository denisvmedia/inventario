package setup

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"io"
	"time"

	"github.com/google/uuid"
	_ "github.com/lib/pq" // PostgreSQL driver

	"go.5x5.cz/inventario/models"
)

// DataSetupManager handles initial dataset setup operations for tenant and user isolation
type DataSetupManager struct {
	db     *sql.DB
	writer io.Writer
}

// NewDataSetupManager creates a new DataSetupManager instance
func NewDataSetupManager(db *sql.DB, writer io.Writer) *DataSetupManager {
	return &DataSetupManager{
		db:     db,
		writer: writer,
	}
}

// SetupOptions contains configuration for initial dataset setup
type SetupOptions struct {
	DefaultTenantID               string
	DefaultTenantName             string
	DefaultTenantSlug             string
	DefaultTenantRegistrationMode models.RegistrationMode
	AdminEmail                    string
	AdminPassword                 string
	AdminName                     string
	DryRun                        bool
}

// DefaultSetupOptions returns default setup options
func DefaultSetupOptions() SetupOptions {
	return SetupOptions{
		DefaultTenantID:               "default-tenant-id",
		DefaultTenantName:             "Default Organization",
		DefaultTenantSlug:             "default",
		DefaultTenantRegistrationMode: models.RegistrationModeClosed,
		AdminEmail:                    "admin@example.com",
		AdminPassword:                 "Change-Me-Admin-1",
		AdminName:                     "System Administrator",
		DryRun:                        false,
	}
}

// SetupResult contains the results of an initial dataset setup operation
type SetupResult struct {
	TenantsCreated      int
	UsersCreated        int
	UsersUpdated        int
	LocationsUpdated    int
	AreasUpdated        int
	CommoditiesUpdated  int
	FilesUpdated        int
	ExportsUpdated      int
	RestoreOpsUpdated   int
	RestoreStepsUpdated int
	Errors              []string
}

// SetupInitialDataset performs the complete initial dataset setup for user isolation
func (m *DataSetupManager) SetupInitialDataset(ctx context.Context, opts SetupOptions) (*SetupResult, error) {
	result := &SetupResult{}

	if opts.DryRun {
		m.printf("=== DRY RUN MODE ===\n")
		m.printf("No actual changes will be made to the database\n\n")
	}

	// Start transaction for atomic setup
	tx, err := m.db.BeginTx(ctx, nil)
	if err != nil {
		return nil, fmt.Errorf("failed to start transaction: %w", err)
	}
	defer tx.Rollback()

	// Step 1: Create default tenant
	m.printf("Step 1: Creating default tenant...\n")
	if err := m.createDefaultTenant(ctx, tx, opts, result); err != nil {
		return result, fmt.Errorf("failed to create default tenant: %w", err)
	}

	// Step 2: Create or update admin user
	m.printf("Step 2: Creating/updating admin user...\n")
	adminUserID, err := m.createOrUpdateAdminUser(ctx, tx, opts, result)
	if err != nil {
		return result, fmt.Errorf("failed to create/update admin user: %w", err)
	}

	// Step 3: Assign users to default tenant
	m.printf("Step 3: Assigning users to default tenant...\n")
	if err := m.assignUsersToDefaultTenant(ctx, tx, opts, result); err != nil {
		return result, fmt.Errorf("failed to assign users to default tenant: %w", err)
	}

	// Step 4: Assign user_id to all entities
	m.printf("Step 4: Assigning user IDs to entities...\n")
	if adminUserID == "" {
		m.printf("  Skipped: there is no admin user in the default tenant to assign them to\n")
	} else if err := m.assignUserIDsToEntities(ctx, tx, opts, adminUserID, result); err != nil {
		return result, fmt.Errorf("failed to assign user IDs to entities: %w", err)
	}

	// Step 5: Validate data integrity
	m.printf("Step 5: Validating data integrity...\n")
	if err := m.validateDataIntegrity(ctx, tx, result); err != nil {
		return result, fmt.Errorf("data integrity validation failed: %w", err)
	}

	if opts.DryRun {
		m.printf("✅ Dry run completed successfully!\n")
		m.printf("No changes were made to the database.\n")
		return result, nil
	}

	// Commit transaction
	if err := tx.Commit(); err != nil {
		return result, fmt.Errorf("failed to commit transaction: %w", err)
	}

	m.printf("✅ Initial dataset setup completed successfully!\n")
	return result, nil
}

// printf writes formatted output to the writer
func (m *DataSetupManager) printf(format string, args ...any) {
	if m.writer != nil {
		fmt.Fprintf(m.writer, format, args...)
	}
}

// createDefaultTenant creates the default tenant if it doesn't exist
func (m *DataSetupManager) createDefaultTenant(ctx context.Context, tx *sql.Tx, opts SetupOptions, result *SetupResult) error {
	// Resolve the registration mode for the default tenant, falling back to the
	// schema-level closed default when the caller did not supply one. Callers
	// (CLI/env) are expected to pre-validate, but we revalidate here so the
	// setup path is safe to call with a zero-value SetupOptions.
	registrationMode := opts.DefaultTenantRegistrationMode
	if registrationMode == "" {
		registrationMode = models.RegistrationModeClosed
	}
	if err := registrationMode.Validate(); err != nil {
		return fmt.Errorf("invalid default tenant registration mode %q: %w", registrationMode, err)
	}

	// Check if tenant already exists
	var exists bool
	err := tx.QueryRowContext(ctx, "SELECT EXISTS(SELECT 1 FROM tenants WHERE id = $1)", opts.DefaultTenantID).Scan(&exists)
	if err != nil {
		return fmt.Errorf("failed to check tenant existence: %w", err)
	}

	if exists {
		m.printf("  Default tenant '%s' already exists\n", opts.DefaultTenantID)
		if opts.DryRun {
			return nil
		}
		// Ensure the existing tenant matches the requested default-tenant settings.
		// This reconciles older bootstrap/migration defaults that may have created the
		// same tenant ID with a different slug or without the is_default flag.
		res, err := tx.ExecContext(ctx, `
			UPDATE tenants
			SET name = $2,
			    slug = $3,
			    status = 'active',
			    is_default = true,
			    registration_mode = $4,
			    updated_at = $5
			WHERE id = $1
			  AND (
			    name IS DISTINCT FROM $2 OR
			    slug IS DISTINCT FROM $3 OR
			    status IS DISTINCT FROM 'active' OR
			    is_default = false OR
			    registration_mode IS DISTINCT FROM $4
			  )`,
			opts.DefaultTenantID, opts.DefaultTenantName, opts.DefaultTenantSlug, string(registrationMode), time.Now())
		if err != nil {
			return fmt.Errorf("failed to reconcile default tenant: %w", err)
		}

		rowsAffected, _ := res.RowsAffected()
		if rowsAffected > 0 {
			m.printf("  ✅ Reconciled default tenant: %s (%s, registration=%s)\n", opts.DefaultTenantName, opts.DefaultTenantSlug, registrationMode)
		} else {
			m.printf("  ✅ Default tenant already configured\n")
		}
		return nil
	}

	if opts.DryRun {
		m.printf("  Would create default tenant: %s (%s, registration=%s)\n", opts.DefaultTenantName, opts.DefaultTenantSlug, registrationMode)
		result.TenantsCreated = 1
		return nil
	}

	// Create default tenant
	now := time.Now()
	_, err = tx.ExecContext(ctx, `
		INSERT INTO tenants (id, name, slug, domain, status, is_default, registration_mode, settings, created_at, updated_at)
		VALUES ($1, $2, $3, NULL, 'active', true, $4, '{}', $5, $6)`,
		opts.DefaultTenantID, opts.DefaultTenantName, opts.DefaultTenantSlug, string(registrationMode), now, now)
	if err != nil {
		return fmt.Errorf("failed to create default tenant: %w", err)
	}

	result.TenantsCreated = 1
	m.printf("  ✅ Created default tenant: %s (registration=%s)\n", opts.DefaultTenantName, registrationMode)
	return nil
}

// createOrUpdateAdminUser creates or updates the admin user
func (m *DataSetupManager) createOrUpdateAdminUser(ctx context.Context, tx *sql.Tx, opts SetupOptions, result *SetupResult) (string, error) {
	// Only the length rule is checked on every run. Helm and Compose run setup
	// on every deploy, also when the admin exists, and setup never changes the
	// password of an admin that exists, so a configured password the rest of
	// the rule refuses must not stop such a run. The whole rule applies where
	// the admin is created, below.
	if err := models.ValidatePasswordLength(opts.AdminPassword); err != nil {
		return "", fmt.Errorf("admin password must be 8 to 256 characters: %w", err)
	}

	// Emails are unique per tenant, so the admin is looked up in the default
	// tenant. Setup never moves a user between tenants: a move is allowed only
	// for a user who belongs to no group and owns no content (#2179), and it
	// needs the photo storage, so it is left to `inventario users update
	// --tenant`. An admin found only in another tenant is left where they are;
	// see adminInAnotherTenant.
	var existingUserID string
	err := tx.QueryRowContext(ctx, "SELECT id FROM users WHERE email = $1 AND tenant_id = $2",
		opts.AdminEmail, opts.DefaultTenantID).Scan(&existingUserID)
	if err == nil {
		m.printf("  Admin user already exists: %s\n", opts.AdminEmail)
		return existingUserID, nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return "", fmt.Errorf("failed to check user existence: %w", err)
	}

	var otherUserID, otherTenantID string
	err = tx.QueryRowContext(ctx, "SELECT id, tenant_id FROM users WHERE email = $1 ORDER BY tenant_id = '' DESC, created_at LIMIT 1",
		opts.AdminEmail).Scan(&otherUserID, &otherTenantID)
	if err == nil && otherTenantID == "" {
		// A user with no tenant at all is assigned, not moved.
		return m.assignAdminToDefaultTenant(ctx, tx, opts, result, otherUserID)
	}
	if err == nil {
		return "", m.adminInAnotherTenant(opts, result, otherTenantID)
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return "", fmt.Errorf("failed to check user existence: %w", err)
	}

	// Create new admin user. The whole password rule applies here, before the
	// dry run reports, so a dry run tells whether the password would be
	// refused.
	if err := models.ValidatePassword(opts.AdminPassword, models.PasswordContext{Email: opts.AdminEmail, Name: opts.AdminName}); err != nil {
		return "", fmt.Errorf("admin password refused: %w", err)
	}
	adminUserID := uuid.New().String()

	if opts.DryRun {
		m.printf("  Would create admin user: %s (%s)\n", opts.AdminName, opts.AdminEmail)
		result.UsersCreated = 1
		return adminUserID, nil
	}

	// Create user with hashed password. users.user_id was a
	// self-referencing legacy column dropped by the TenantAwareEntityID
	// refactor (issue #1289 Gap B) — no need to populate it here.
	user := models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: adminUserID},
			TenantID: opts.DefaultTenantID,
		},
		Email:    opts.AdminEmail,
		Name:     opts.AdminName,
		IsActive: true,
	}

	err = user.SetPassword(opts.AdminPassword)
	if err != nil {
		return "", fmt.Errorf("failed to hash password: %w", err)
	}

	now := time.Now()
	_, err = tx.ExecContext(ctx, `
		INSERT INTO users (id, email, password_hash, name, is_active, tenant_id, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
		adminUserID, user.Email, user.PasswordHash, user.Name, user.IsActive,
		user.TenantID, now, now)
	if err != nil {
		return "", fmt.Errorf("failed to create admin user: %w", err)
	}

	result.UsersCreated = 1
	m.printf("  ✅ Created admin user: %s\n", opts.AdminName)
	return adminUserID, nil
}

// adminInAnotherTenant handles an admin email that exists only in another
// tenant. When this run created the default tenant, the database most likely
// holds restored data under another tenant ID than the one configured, and
// carrying on would set up an empty default tenant next to it, so the run
// fails. When the default tenant was already there, an operator moved the
// admin on purpose: the run warns and goes on without creating or moving
// anyone, and returns no admin ID.
func (m *DataSetupManager) adminInAnotherTenant(opts SetupOptions, result *SetupResult, otherTenantID string) error {
	if result.TenantsCreated > 0 {
		return fmt.Errorf(
			"admin user %s exists in tenant %s, and the default tenant %s did not exist before this run; "+
				"setup does not move users between tenants",
			opts.AdminEmail, otherTenantID, opts.DefaultTenantID)
	}
	m.printf("  WARNING: admin user %s is in tenant %s, not in the default tenant %s; "+
		"setup leaves them there and creates no admin\n", opts.AdminEmail, otherTenantID, opts.DefaultTenantID)
	return nil
}

// assignAdminToDefaultTenant puts an admin user that has no tenant into the
// default tenant.
func (m *DataSetupManager) assignAdminToDefaultTenant(ctx context.Context, tx *sql.Tx, opts SetupOptions, result *SetupResult, userID string) (string, error) {
	if opts.DryRun {
		m.printf("  Would assign existing admin user to the default tenant: %s\n", opts.AdminEmail)
		result.UsersUpdated = 1
		return userID, nil
	}
	_, err := tx.ExecContext(ctx, `
		UPDATE users
		SET tenant_id = $1, updated_at = $2
		WHERE id = $3 AND tenant_id = ''`,
		opts.DefaultTenantID, time.Now(), userID)
	if err != nil {
		return "", fmt.Errorf("failed to assign admin user to the default tenant: %w", err)
	}
	result.UsersUpdated = 1
	m.printf("  ✅ Assigned existing admin user to the default tenant: %s\n", opts.AdminEmail)
	return userID, nil
}

// assignUsersToDefaultTenant assigns all users to the default tenant
func (m *DataSetupManager) assignUsersToDefaultTenant(ctx context.Context, tx *sql.Tx, opts SetupOptions, result *SetupResult) error {
	if opts.DryRun {
		var count int
		err := tx.QueryRowContext(ctx, "SELECT COUNT(*) FROM users WHERE tenant_id IS NULL OR tenant_id = ''").Scan(&count)
		if err != nil {
			return fmt.Errorf("failed to count users without tenant: %w", err)
		}
		m.printf("  Would assign %d users to default tenant\n", count)
		return nil
	}

	// Update users without tenant_id. users.user_id was dropped by issue
	// #1289 Gap B — the row's own id column is authoritative.
	res, err := tx.ExecContext(ctx, `
		UPDATE users
		SET tenant_id = $1, updated_at = $2
		WHERE tenant_id IS NULL OR tenant_id = ''`,
		opts.DefaultTenantID, time.Now())
	if err != nil {
		return fmt.Errorf("failed to assign users to default tenant: %w", err)
	}

	rowsAffected, _ := res.RowsAffected()
	if rowsAffected > 0 {
		result.UsersUpdated += int(rowsAffected)
		m.printf("  ✅ Assigned %d users to default tenant\n", rowsAffected)
	} else {
		m.printf("  ✅ All users already have tenant assignments\n")
	}

	return nil
}

// assignUserIDsToEntities assigns user_id to all entities that don't have one
func (m *DataSetupManager) assignUserIDsToEntities(ctx context.Context, tx *sql.Tx, opts SetupOptions, adminUserID string, result *SetupResult) error {
	// Define entity tables and their update logic
	entities := []struct {
		table       string
		description string
		resultField *int
	}{
		{"locations", "locations", &result.LocationsUpdated},
		{"areas", "areas", &result.AreasUpdated},
		{"commodities", "commodities", &result.CommoditiesUpdated},
		{"files", "files", &result.FilesUpdated},
		{"exports", "exports", &result.ExportsUpdated},
		// `images` / `invoices` / `manuals` were removed under #1421 — those
		// rows live in `files` now and the tables themselves are gone.
		{"restore_operations", "restore operations", &result.RestoreOpsUpdated},
		{"restore_steps", "restore steps", &result.RestoreStepsUpdated},
	}

	for _, entity := range entities {
		if err := m.assignUserIDToTable(ctx, tx, entity.table, entity.description, adminUserID, opts, entity.resultField); err != nil {
			return fmt.Errorf("failed to assign user IDs to %s: %w", entity.table, err)
		}
	}

	return nil
}

// assignUserIDToTable assigns created_by_user_id (formerly user_id) to a specific table
func (m *DataSetupManager) assignUserIDToTable(ctx context.Context, tx *sql.Tx, table, description, adminUserID string, opts SetupOptions, resultField *int) error {
	if opts.DryRun {
		var count int
		err := tx.QueryRowContext(ctx, fmt.Sprintf("SELECT COUNT(*) FROM %s WHERE created_by_user_id IS NULL OR created_by_user_id = ''", table)).Scan(&count)
		if err != nil {
			return fmt.Errorf("failed to count %s without created_by_user_id: %w", table, err)
		}
		m.printf("  Would assign user IDs to %d %s\n", count, description)
		*resultField = count
		return nil
	}

	// Strategy: Assign all entities to the admin user
	// In a real setup, you might want more sophisticated logic based on creation patterns
	res, err := tx.ExecContext(ctx, fmt.Sprintf(`
		UPDATE %s
		SET created_by_user_id = $1, tenant_id = COALESCE(NULLIF(tenant_id, ''), $2)
		WHERE created_by_user_id IS NULL OR created_by_user_id = ''`, table),
		adminUserID, opts.DefaultTenantID)
	if err != nil {
		return fmt.Errorf("failed to assign user IDs to %s: %w", table, err)
	}

	rowsAffected, _ := res.RowsAffected()
	*resultField = int(rowsAffected)

	if rowsAffected > 0 {
		m.printf("  ✅ Assigned user IDs to %d %s\n", rowsAffected, description)
	} else {
		m.printf("  ✅ All %s already have user assignments\n", description)
	}

	return nil
}

// validateDataIntegrity validates that data tables have proper
// created_by_user_id assignments. users.user_id used to be validated here
// too but the column was dropped by issue #1289 Gap B — the row's own id
// column is authoritative now.
func (m *DataSetupManager) validateDataIntegrity(ctx context.Context, tx *sql.Tx, result *SetupResult) error {
	// Validate data tables (use created_by_user_id)
	dataValidations := []struct {
		table       string
		description string
	}{
		{"locations", "locations"},
		{"areas", "areas"},
		{"commodities", "commodities"},
		{"files", "files"},
		{"exports", "exports"},
		// images / invoices / manuals tables were dropped under #1421.
		{"restore_operations", "restore operations"},
		{"restore_steps", "restore steps"},
	}

	m.printf("  Checking entity created_by_user_id assignments...\n")
	for _, validation := range dataValidations {
		var missingCount int
		err := tx.QueryRowContext(ctx,
			fmt.Sprintf("SELECT COUNT(*) FROM %s WHERE created_by_user_id IS NULL OR created_by_user_id = ''", validation.table)).Scan(&missingCount)
		if err != nil {
			result.Errors = append(result.Errors, fmt.Sprintf("Failed to validate %s: %v", validation.table, err))
			continue
		}

		if missingCount > 0 {
			result.Errors = append(result.Errors, fmt.Sprintf("%d %s have missing created_by_user_id", missingCount, validation.description))
		} else {
			m.printf("    ✅ All %s have created_by_user_id assigned\n", validation.description)
		}
	}

	// Validate foreign key constraints
	m.printf("  Checking foreign key constraints...\n")
	fkValidations := []struct {
		table       string
		description string
		query       string
	}{
		{"users", "users with invalid tenant references",
			"SELECT COUNT(*) FROM users u LEFT JOIN tenants t ON u.tenant_id = t.id WHERE t.id IS NULL"},
		// users.user_id self-FK was dropped in #1289 Gap B — nothing to validate here.
		{"locations", "locations with invalid created_by_user references",
			"SELECT COUNT(*) FROM locations l LEFT JOIN users u ON l.created_by_user_id = u.id WHERE u.id IS NULL"},
		{"areas", "areas with invalid created_by_user references",
			"SELECT COUNT(*) FROM areas a LEFT JOIN users u ON a.created_by_user_id = u.id WHERE u.id IS NULL"},
		{"commodities", "commodities with invalid created_by_user references",
			"SELECT COUNT(*) FROM commodities c LEFT JOIN users u ON c.created_by_user_id = u.id WHERE u.id IS NULL"},
	}

	for _, fkValidation := range fkValidations {
		var invalidCount int
		err := tx.QueryRowContext(ctx, fkValidation.query).Scan(&invalidCount)
		if err != nil {
			result.Errors = append(result.Errors, fmt.Sprintf("Failed to validate %s: %v", fkValidation.description, err))
			continue
		}

		if invalidCount > 0 {
			result.Errors = append(result.Errors, fmt.Sprintf("%d %s", invalidCount, fkValidation.description))
		} else {
			m.printf("    ✅ No invalid %s\n", fkValidation.description)
		}
	}

	if len(result.Errors) > 0 {
		return fmt.Errorf("data integrity validation failed with %d errors", len(result.Errors))
	}

	m.printf("  ✅ Data integrity validation passed\n")
	return nil
}

// PrintSetupSummary prints a summary of the setup results to the writer
func (r *SetupResult) PrintSetupSummary(writer io.Writer) {
	fmt.Fprintf(writer, "\n=== INITIAL DATASET SETUP SUMMARY ===\n")
	fmt.Fprintf(writer, "Tenants created: %d\n", r.TenantsCreated)
	fmt.Fprintf(writer, "Users created: %d\n", r.UsersCreated)
	fmt.Fprintf(writer, "Users updated: %d\n", r.UsersUpdated)
	fmt.Fprintf(writer, "Locations updated: %d\n", r.LocationsUpdated)
	fmt.Fprintf(writer, "Areas updated: %d\n", r.AreasUpdated)
	fmt.Fprintf(writer, "Commodities updated: %d\n", r.CommoditiesUpdated)
	fmt.Fprintf(writer, "Files updated: %d\n", r.FilesUpdated)
	fmt.Fprintf(writer, "Exports updated: %d\n", r.ExportsUpdated)
	fmt.Fprintf(writer, "Restore operations updated: %d\n", r.RestoreOpsUpdated)
	fmt.Fprintf(writer, "Restore steps updated: %d\n", r.RestoreStepsUpdated)

	if len(r.Errors) > 0 {
		fmt.Fprintf(writer, "\n❌ Errors encountered: %d\n", len(r.Errors))
		for i, err := range r.Errors {
			fmt.Fprintf(writer, "  %d. %s\n", i+1, err)
		}
	} else {
		fmt.Fprintf(writer, "\n✅ No errors encountered\n")
	}
}
