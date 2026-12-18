package setup_test

import (
	"bytes"
	"context"
	"database/sql"
	"fmt"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/google/uuid"
	_ "github.com/lib/pq" // PostgreSQL driver

	"go.5x5.cz/inventario/cmd/inventario/db/setup"
	"go.5x5.cz/inventario/internal/pgtest"
	"go.5x5.cz/inventario/models"
)

func TestDataSetupManager_SetupInitialDataset_DryRun(t *testing.T) {
	c := qt.New(t)

	// Create in-memory database for testing
	db := setupTestDatabase(c)
	defer db.Close()

	var buf bytes.Buffer
	manager := setup.NewDataSetupManager(db, &buf)
	opts := setup.DefaultSetupOptions()
	opts.DryRun = true

	result, err := manager.SetupInitialDataset(context.Background(), opts)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)

	// In dry run mode, no actual changes should be made
	// Verify that no tenant was actually created
	var tenantCount int
	err = db.QueryRow("SELECT COUNT(*) FROM tenants").Scan(&tenantCount)
	c.Assert(err, qt.IsNil)
	c.Assert(tenantCount, qt.Equals, 0)

	// Verify output was written
	output := buf.String()
	c.Assert(output, qt.Contains, "DRY RUN MODE")
}

func TestDataSetupManager_SetupInitialDataset_CreateDefaultTenant(t *testing.T) {
	c := qt.New(t)

	db := setupTestDatabase(c)
	defer db.Close()

	var buf bytes.Buffer
	manager := setup.NewDataSetupManager(db, &buf)
	opts := setup.DefaultSetupOptions()
	opts.DefaultTenantName = "Test Organization"
	opts.DefaultTenantSlug = "test-org"
	opts.DefaultTenantRegistrationMode = models.RegistrationModeOpen

	result, err := manager.SetupInitialDataset(context.Background(), opts)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)
	c.Assert(result.TenantsCreated, qt.Equals, 1)

	// Verify tenant was created with the requested registration mode so that
	// callers can explicitly open registration for bootstrap/e2e scenarios.
	var tenant models.Tenant
	err = db.QueryRow("SELECT id, name, slug, status, registration_mode FROM tenants WHERE id = $1",
		opts.DefaultTenantID).Scan(&tenant.ID, &tenant.Name, &tenant.Slug, &tenant.Status, &tenant.RegistrationMode)
	c.Assert(err, qt.IsNil)
	c.Assert(tenant.Name, qt.Equals, "Test Organization")
	c.Assert(tenant.Slug, qt.Equals, "test-org")
	c.Assert(tenant.Status, qt.Equals, models.TenantStatusActive)
	c.Assert(tenant.RegistrationMode, qt.Equals, models.RegistrationModeOpen)
}

func TestDataSetupManager_SetupInitialDataset_ReconcilesExistingDefaultTenant(t *testing.T) {
	c := qt.New(t)

	db := setupTestDatabase(c)
	defer db.Close()

	_, err := db.Exec(`
		INSERT INTO tenants (id, name, slug, domain, status, is_default, settings, created_at, updated_at)
		VALUES ($1, $2, $3, NULL, 'active', false, '{}', $4, $5)`,
		"test-tenant-id", "Test Organization", "test-org", time.Now(), time.Now())
	c.Assert(err, qt.IsNil)

	var buf bytes.Buffer
	manager := setup.NewDataSetupManager(db, &buf)
	opts := setup.DefaultSetupOptions()
	opts.DefaultTenantID = "test-tenant-id"
	opts.DefaultTenantRegistrationMode = models.RegistrationModeOpen

	result, err := manager.SetupInitialDataset(context.Background(), opts)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)
	c.Assert(result.TenantsCreated, qt.Equals, 0)

	var tenant models.Tenant
	var isDefault bool
	err = db.QueryRow("SELECT id, name, slug, status, is_default, registration_mode FROM tenants WHERE id = $1",
		opts.DefaultTenantID).Scan(&tenant.ID, &tenant.Name, &tenant.Slug, &tenant.Status, &isDefault, &tenant.RegistrationMode)
	c.Assert(err, qt.IsNil)
	c.Assert(tenant.Name, qt.Equals, opts.DefaultTenantName)
	c.Assert(tenant.Slug, qt.Equals, opts.DefaultTenantSlug)
	c.Assert(tenant.Status, qt.Equals, models.TenantStatusActive)
	c.Assert(isDefault, qt.IsTrue)
	c.Assert(tenant.RegistrationMode, qt.Equals, models.RegistrationModeOpen)
	c.Assert(buf.String(), qt.Contains, "Reconciled default tenant")
}

func TestDataSetupManager_SetupInitialDataset_CreateAdminUser(t *testing.T) {
	c := qt.New(t)

	db := setupTestDatabase(c)
	defer db.Close()

	var buf bytes.Buffer
	manager := setup.NewDataSetupManager(db, &buf)
	opts := setup.DefaultSetupOptions()
	opts.AdminEmail = "test@example.com"
	opts.AdminName = "Test Admin"

	result, err := manager.SetupInitialDataset(context.Background(), opts)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)
	c.Assert(result.UsersCreated, qt.Equals, 1)

	// Verify admin user was created
	var user models.User
	err = db.QueryRow("SELECT id, email, name, tenant_id FROM users WHERE email = $1",
		opts.AdminEmail).Scan(&user.ID, &user.Email, &user.Name, &user.TenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(user.Email, qt.Equals, "test@example.com")
	c.Assert(user.Name, qt.Equals, "Test Admin")
	c.Assert(user.TenantID, qt.Equals, opts.DefaultTenantID)
}

// Setup never moves a user between tenants (#2179). An admin email found only
// in another tenant while the default tenant does not exist yet, as on a
// database restored under another tenant ID, fails the run with the tenant
// named, and nothing is written.
func TestDataSetupManager_SetupInitialDataset_AdminInAnotherTenant(t *testing.T) {
	c := qt.New(t)

	db := setupTestDatabase(c)
	defer db.Close()

	otherTenantID := "temp-tenant-" + uuid.New().String()
	_, err := db.Exec(`
		INSERT INTO tenants (id, name, slug, domain, status, settings, created_at, updated_at)
		VALUES ($1, $2, $3, NULL, 'active', '{}', $4, $5)`,
		otherTenantID, "Other Tenant", "temp-"+uuid.New().String(), time.Now(), time.Now())
	c.Assert(err, qt.IsNil)

	existingUserID := uuid.New().String()
	_, err = db.Exec(`
		INSERT INTO users (id, email, password_hash, name, is_active, tenant_id, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
		existingUserID, "existing@example.com", "hash", "Existing User", true, otherTenantID, time.Now(), time.Now())
	c.Assert(err, qt.IsNil)

	for _, dryRun := range []bool{true, false} {
		var buf bytes.Buffer
		manager := setup.NewDataSetupManager(db, &buf)
		opts := setup.DefaultSetupOptions()
		opts.AdminEmail = "existing@example.com"
		opts.DryRun = dryRun

		_, err = manager.SetupInitialDataset(context.Background(), opts)
		c.Assert(err, qt.ErrorMatches, `.*exists in tenant `+otherTenantID+`, and the default tenant .* did not exist before this run.*`, qt.Commentf("dry run: %v", dryRun))
	}

	var tenantID string
	err = db.QueryRow("SELECT tenant_id FROM users WHERE id = $1", existingUserID).Scan(&tenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(tenantID, qt.Equals, otherTenantID)
	var defaultTenants int
	err = db.QueryRow("SELECT COUNT(*) FROM tenants WHERE id = $1", setup.DefaultSetupOptions().DefaultTenantID).Scan(&defaultTenants)
	c.Assert(err, qt.IsNil)
	c.Assert(defaultTenants, qt.Equals, 0)
}

// An admin an operator moved out of an existing default tenant stays where
// they are: later runs warn, create no second admin and succeed, so the
// init-data job keeps passing.
func TestDataSetupManager_SetupInitialDataset_AdminMovedOutOfTheDefaultTenant(t *testing.T) {
	c := qt.New(t)

	db := setupTestDatabase(c)
	defer db.Close()

	opts := setup.DefaultSetupOptions()
	opts.AdminEmail = "moved@example.com"
	_, err := setup.NewDataSetupManager(db, nil).SetupInitialDataset(context.Background(), opts)
	c.Assert(err, qt.IsNil)

	otherTenantID := "temp-tenant-" + uuid.New().String()
	_, err = db.Exec(`
		INSERT INTO tenants (id, name, slug, domain, status, settings, created_at, updated_at)
		VALUES ($1, $2, $3, NULL, 'active', '{}', $4, $5)`,
		otherTenantID, "Other Tenant", "temp-"+uuid.New().String(), time.Now(), time.Now())
	c.Assert(err, qt.IsNil)
	_, err = db.Exec("UPDATE users SET tenant_id = $1 WHERE email = $2", otherTenantID, opts.AdminEmail)
	c.Assert(err, qt.IsNil)

	for _, dryRun := range []bool{true, false} {
		var buf bytes.Buffer
		opts.DryRun = dryRun
		result, err := setup.NewDataSetupManager(db, &buf).SetupInitialDataset(context.Background(), opts)
		c.Assert(err, qt.IsNil, qt.Commentf("dry run: %v", dryRun))
		c.Assert(result.UsersCreated, qt.Equals, 0)
		c.Assert(buf.String(), qt.Contains, "WARNING: admin user moved@example.com is in tenant "+otherTenantID)
	}

	var tenantID string
	var users int
	err = db.QueryRow("SELECT tenant_id, (SELECT COUNT(*) FROM users WHERE email = $1) FROM users WHERE email = $1", opts.AdminEmail).Scan(&tenantID, &users)
	c.Assert(err, qt.IsNil)
	c.Assert(tenantID, qt.Equals, otherTenantID)
	c.Assert(users, qt.Equals, 1)
}

// An admin that already exists in the default tenant is reused, not created
// again.
func TestDataSetupManager_SetupInitialDataset_AdminInDefaultTenant(t *testing.T) {
	c := qt.New(t)

	db := setupTestDatabase(c)
	defer db.Close()

	opts := setup.DefaultSetupOptions()
	opts.AdminEmail = "existing@example.com"
	_, err := setup.NewDataSetupManager(db, nil).SetupInitialDataset(context.Background(), opts)
	c.Assert(err, qt.IsNil)

	result, err := setup.NewDataSetupManager(db, nil).SetupInitialDataset(context.Background(), opts)
	c.Assert(err, qt.IsNil)
	c.Assert(result.UsersCreated, qt.Equals, 0)

	var users int
	err = db.QueryRow("SELECT COUNT(*) FROM users WHERE email = $1", opts.AdminEmail).Scan(&users)
	c.Assert(err, qt.IsNil)
	c.Assert(users, qt.Equals, 1)
}

// Helm and Compose run setup on every deploy. An admin whose password the
// password rule came to refuse after it was stored must not stop the run:
// the rule applies only when setup creates the admin.
func TestDataSetupManager_SetupInitialDataset_ExistingAdminKeepsARefusedPassword(t *testing.T) {
	c := qt.New(t)

	db := setupTestDatabase(c)
	defer db.Close()

	opts := setup.DefaultSetupOptions()
	opts.AdminEmail = "existing@example.com"
	_, err := setup.NewDataSetupManager(db, nil).SetupInitialDataset(context.Background(), opts)
	c.Assert(err, qt.IsNil)

	opts.AdminPassword = "Admin123"
	c.Assert(models.ValidatePassword(opts.AdminPassword, models.PasswordContext{}), qt.IsNotNil)
	result, err := setup.NewDataSetupManager(db, nil).SetupInitialDataset(context.Background(), opts)
	c.Assert(err, qt.IsNil)
	c.Assert(result.UsersCreated, qt.Equals, 0)
}

// A new admin gets the whole password rule, in a dry run too.
func TestDataSetupManager_SetupInitialDataset_RefusesACommonPasswordForANewAdmin(t *testing.T) {
	for _, dryRun := range []bool{false, true} {
		t.Run(fmt.Sprintf("dry run %t", dryRun), func(t *testing.T) {
			c := qt.New(t)

			db := setupTestDatabase(c)
			defer db.Close()

			opts := setup.DefaultSetupOptions()
			opts.AdminPassword = "Admin123"
			opts.DryRun = dryRun
			_, err := setup.NewDataSetupManager(db, nil).SetupInitialDataset(context.Background(), opts)
			c.Assert(err, qt.ErrorMatches, "failed to create/update admin user: admin password refused: password is one of the most common passwords, or one of them with digits or symbols added")

			var users int
			c.Assert(db.QueryRow("SELECT COUNT(*) FROM users").Scan(&users), qt.IsNil)
			c.Assert(users, qt.Equals, 0)
		})
	}
}

func TestDataSetupManager_SetupInitialDataset_AssignUserIDsToEntities(t *testing.T) {
	c := qt.New(t)

	db := setupTestDatabase(c)
	defer db.Close()

	// Create a temporary tenant and user first: tenant_id is NOT NULL with an
	// FK, and the entities below reference the user.
	tempTenantID := "temp-tenant-" + uuid.New().String()
	_, err := db.Exec(`
		INSERT INTO tenants (id, name, slug, domain, status, settings, created_at, updated_at)
		VALUES ($1, $2, $3, NULL, 'active', '{}', $4, $5)`,
		tempTenantID, "Temp Tenant", "temp-"+uuid.New().String(), time.Now(), time.Now())
	c.Assert(err, qt.IsNil)

	tempUserID := uuid.New().String()
	_, err = db.Exec(`
		INSERT INTO users (id, email, password_hash, name, is_active, tenant_id, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
		tempUserID, "temp@example.com", "hash", "Temp User", true, tempTenantID, time.Now(), time.Now())
	c.Assert(err, qt.IsNil)

	// Create a group for the test data (group_id is NOT NULL on data tables)
	testGroupID := uuid.New().String()
	testGroupSlug := uuid.New().String()[:22]
	_, err = db.Exec(`
		INSERT INTO location_groups (id, uuid, slug, name, status, created_by, tenant_id, created_at, updated_at)
		VALUES ($1, $1, $2, 'Test Group', 'active', $3, $4, $5, $6)`,
		testGroupID, testGroupSlug, tempUserID, tempTenantID, time.Now(), time.Now())
	c.Assert(err, qt.IsNil)

	// Create test data with temporary tenant/user first
	locationID := uuid.New().String()
	_, err = db.Exec(`
		INSERT INTO locations (id, name, address, tenant_id, created_by_user_id, group_id)
		VALUES ($1, $2, $3, $4, $5, $6)`,
		locationID, "Test Location", "123 Test St", tempTenantID, tempUserID, testGroupID)
	c.Assert(err, qt.IsNil)

	areaID := uuid.New().String()
	_, err = db.Exec(`
		INSERT INTO areas (id, name, location_id, tenant_id, created_by_user_id, group_id)
		VALUES ($1, $2, $3, $4, $5, $6)`,
		areaID, "Test Area", locationID, tempTenantID, tempUserID, testGroupID)
	c.Assert(err, qt.IsNil)

	// Now update them to have empty created_by_user_id to simulate entities that need user assignment
	// We need to temporarily disable foreign key constraints for this
	_, err = db.Exec(`SET session_replication_role = replica;`)
	c.Assert(err, qt.IsNil)

	_, err = db.Exec(`UPDATE locations SET created_by_user_id = '' WHERE id = $1`, locationID)
	c.Assert(err, qt.IsNil)

	_, err = db.Exec(`UPDATE areas SET created_by_user_id = '' WHERE id = $1`, areaID)
	c.Assert(err, qt.IsNil)

	// Re-enable foreign key constraints
	_, err = db.Exec(`SET session_replication_role = DEFAULT;`)
	c.Assert(err, qt.IsNil)

	var buf bytes.Buffer
	manager := setup.NewDataSetupManager(db, &buf)
	opts := setup.DefaultSetupOptions()

	result, err := manager.SetupInitialDataset(context.Background(), opts)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)
	c.Assert(result.LocationsUpdated, qt.Equals, 1)
	c.Assert(result.AreasUpdated, qt.Equals, 1)

	// Verify entities were assigned created_by_user_id
	var locationUserID, areaUserID string
	err = db.QueryRow("SELECT created_by_user_id FROM locations WHERE id = $1", locationID).Scan(&locationUserID)
	c.Assert(err, qt.IsNil)
	c.Assert(locationUserID, qt.Not(qt.Equals), "")

	err = db.QueryRow("SELECT created_by_user_id FROM areas WHERE id = $1", areaID).Scan(&areaUserID)
	c.Assert(err, qt.IsNil)
	c.Assert(areaUserID, qt.Not(qt.Equals), "")
}

func TestSetupResult_PrintSetupSummary(t *testing.T) {
	c := qt.New(t)

	result := &setup.SetupResult{
		TenantsCreated:     1,
		UsersCreated:       1,
		LocationsUpdated:   5,
		CommoditiesUpdated: 10,
		Errors:             []string{"Test error 1", "Test error 2"},
	}

	var buf bytes.Buffer
	result.PrintSetupSummary(&buf)

	output := buf.String()
	c.Assert(output, qt.Contains, "INITIAL DATASET SETUP SUMMARY")
	c.Assert(output, qt.Contains, "Tenants created: 1")
	c.Assert(output, qt.Contains, "Users created: 1")
	c.Assert(output, qt.Contains, "Locations updated: 5")
	c.Assert(output, qt.Contains, "Commodities updated: 10")
	c.Assert(output, qt.Contains, "Errors encountered: 2")
	c.Assert(output, qt.Contains, "Test error 1")
	c.Assert(output, qt.Contains, "Test error 2")
}

func TestDefaultSetupOptions(t *testing.T) {
	c := qt.New(t)

	opts := setup.DefaultSetupOptions()

	c.Assert(opts.DefaultTenantID, qt.Equals, "default-tenant-id")
	c.Assert(opts.DefaultTenantName, qt.Equals, "Default Organization")
	c.Assert(opts.DefaultTenantSlug, qt.Equals, "default")
	c.Assert(opts.DefaultTenantRegistrationMode, qt.Equals, models.RegistrationModeClosed)
	c.Assert(opts.AdminEmail, qt.Equals, "admin@example.com")
	c.Assert(opts.AdminPassword, qt.Equals, "Change-Me-Admin-1")
	c.Assert(opts.AdminName, qt.Equals, "System Administrator")
	c.Assert(opts.DryRun, qt.IsFalse)
}

// setupTestDatabase creates a test database for testing
// This function will skip the test if PostgreSQL test database is not available
func setupTestDatabase(c *qt.C) *sql.DB {
	dsn := pgtest.DSN(c)
	prepareSchema(c.TB.(*testing.T), dsn)

	db, err := sql.Open("postgres", dsn)
	if err != nil {
		c.Skip("PostgreSQL test database not available:", err)
	}

	// Test connection
	if err := db.Ping(); err != nil {
		c.Skip("PostgreSQL test database not reachable:", err)
	}

	// Clean up any existing test data
	cleanupSQL := `
		DELETE FROM areas WHERE name LIKE 'Test%';
		DELETE FROM locations WHERE name LIKE 'Test%';
		DELETE FROM users WHERE email LIKE '%test%' OR email LIKE '%example.com';
			DELETE FROM tenants WHERE slug LIKE 'test%' OR slug LIKE 'temp%' OR slug = 'default' OR id = 'default-tenant-id' OR id = 'test-tenant-id' OR id LIKE 'temp-tenant-%';
	`

	_, err = db.Exec(cleanupSQL)
	if err != nil {
		c.Logf("Warning: Could not clean up test data: %v", err)
	}

	return db
}
