package update_test

import (
	"bytes"
	"context"
	"os"
	"testing"

	"github.com/alicebob/miniredis/v2"
	qt "github.com/frankban/quicktest"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"

	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/cmd/inventario/shared/tokenblacklist"
	"go.5x5.cz/inventario/cmd/inventario/users/update"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
)

const testDSN = "postgres://test:test@localhost/test"

// TestMain lowers the bcrypt cost factor used by models.User.SetPassword for
// this test binary so the password-change fixtures don't pay the production
// bcrypt.DefaultCost. Production CLI callers keep DefaultCost.
func TestMain(m *testing.M) {
	models.SetBcryptCostForTesting(nil, bcrypt.MinCost)
	os.Exit(m.Run())
}

// seededRegistry registers a memory registry under the "postgres" name and
// pre-populates a tenant plus a single user. The same in-memory store backs
// every FactorySet the registered factory hands out (including the one the
// admin service opens), so tests can read the user back through `fs` to assert
// on the persisted state. The created user's server-generated ID is returned
// because UserRegistry.Create ignores any caller-supplied ID.
func seededRegistry(c *qt.C) (fs *registry.FactorySet, userID string) {
	newFn, _ := memory.NewMemoryRegistrySet()

	// Build and seed the store exactly once, then hand the same FactorySet to
	// every caller of the registered factory so the admin service shares it.
	factorySet, err := newFn(registry.Config(testDSN))
	c.Assert(err, qt.IsNil)

	serviceRegistrySet := factorySet.CreateServiceRegistrySet()
	ctx := context.Background()

	_, err = serviceRegistrySet.TenantRegistry.Create(ctx, models.Tenant{
		EntityID: models.EntityID{ID: "test-tenant"},
		Name:     "Test Tenant",
		Slug:     "test-tenant",
		Status:   models.TenantStatusActive,
	})
	c.Assert(err, qt.IsNil)

	user := models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			TenantID: "test-tenant",
		},
		Email:    "user@example.com",
		Name:     "Original Name",
		IsActive: true,
	}
	err = user.SetPassword("OriginalPass123")
	c.Assert(err, qt.IsNil)

	created, err := serviceRegistrySet.UserRegistry.Create(ctx, user)
	c.Assert(err, qt.IsNil)

	wrappedNewFn := func(_ registry.Config) (*registry.FactorySet, error) {
		return factorySet, nil
	}
	registry.Register("postgres", wrappedNewFn)
	c.Cleanup(func() {
		registry.Unregister("postgres")
	})

	return factorySet, created.ID
}

func readUser(c *qt.C, fs *registry.FactorySet, id string) *models.User {
	user, err := fs.CreateServiceRegistrySet().UserRegistry.Get(context.Background(), id)
	c.Assert(err, qt.IsNil)
	return user
}

// seedSecondTenant adds an additional active tenant to the same store backing
// fs so cross-tenant move tests have a destination to move the user into. The
// server-generated tenant ID is returned because TenantRegistry.Create ignores
// any caller-supplied ID; the slug stays stable for --tenant resolution.
func seedSecondTenant(c *qt.C, fs *registry.FactorySet, slug string) (tenantID string) {
	created, err := fs.CreateServiceRegistrySet().TenantRegistry.Create(context.Background(), models.Tenant{
		Name:   "Other Tenant",
		Slug:   slug,
		Status: models.TenantStatusActive,
	})
	c.Assert(err, qt.IsNil)
	return created.ID
}

func TestCommand_New(t *testing.T) {
	c := qt.New(t)

	seededRegistry(c)

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	c.Assert(cmd, qt.IsNotNil)
	c.Assert(cmd.Cmd(), qt.IsNotNil)
	c.Assert(cmd.Cmd().Use, qt.Equals, "update <user-id-or-email>")
	c.Assert(cmd.Cmd().Short, qt.Equals, "Update an existing user")
}

func TestCommand_Flags(t *testing.T) {
	c := qt.New(t)

	seededRegistry(c)

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cobraCmd := cmd.Cmd()

	expectedFlags := []string{
		"dry-run",
		"email",
		"name",
		"active",
		"tenant",
		"password",
		"upload-location",
		"token-blacklist-redis-url",
	}
	for _, flagName := range expectedFlags {
		flag := cobraCmd.Flags().Lookup(flagName)
		c.Assert(flag, qt.IsNotNil, qt.Commentf("Flag %s should exist", flagName))
	}

	// The dead --role flag must NOT exist.
	c.Assert(cobraCmd.Flags().Lookup("role"), qt.IsNil)
	// The dead --interactive flag was never consumed and must NOT exist.
	c.Assert(cobraCmd.Flags().Lookup("interactive"), qt.IsNil)
}

// TestCommand_LiveUpdate_Mutates is the regression guard against the old no-op
// stub: a live update must actually persist the requested changes.
func TestCommand_LiveUpdate_Mutates(t *testing.T) {
	c := qt.New(t)

	fs, userID := seededRegistry(c)

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cobraCmd := cmd.Cmd()

	var out bytes.Buffer
	cobraCmd.SetOut(&out)
	cobraCmd.SetArgs([]string{
		"user@example.com",
		"--name=New Name",
		"--active=false",
	})

	err := cobraCmd.Execute()
	c.Assert(err, qt.IsNil)

	updated := readUser(c, fs, userID)
	c.Assert(updated.Name, qt.Equals, "New Name")
	c.Assert(updated.IsActive, qt.IsFalse)
	// Untouched fields are preserved.
	c.Assert(updated.Email, qt.Equals, "user@example.com")
}

// TestCommand_LiveUpdate_MovesTenant verifies that a live --tenant update
// moves a user who belongs to no group and owns nothing.
func TestCommand_LiveUpdate_MovesTenant(t *testing.T) {
	c := qt.New(t)
	t.Setenv("INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL", "")

	fs, userID := seededRegistry(c)
	otherTenantID := seedSecondTenant(c, fs, "other-tenant")

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cobraCmd := cmd.Cmd()

	var out bytes.Buffer
	cobraCmd.SetOut(&out)
	cobraCmd.SetArgs([]string{
		"user@example.com",
		"--tenant=other-tenant",
		"--upload-location=mem://",
	})

	err := cobraCmd.Execute()
	c.Assert(err, qt.IsNil)
	c.Assert(out.String(), qt.Contains, "sessions and API tokens were revoked")
	c.Assert(out.String(), qt.Contains, tokenblacklist.NotStampedNote)

	moved := readUser(c, fs, userID)
	c.Assert(moved.TenantID, qt.Equals, otherTenantID)
}

// With the server's blacklist in Redis, a tenant move stamps the user there,
// so the access tokens issued in the old tenant stop working in the new one.
func TestCommand_LiveUpdate_MoveStampsTheServersBlacklist(t *testing.T) {
	c := qt.New(t)
	mr := miniredis.RunT(t)
	fs, userID := seededRegistry(c)
	seedSecondTenant(c, fs, "other-tenant")

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	var out bytes.Buffer
	cmd.Cmd().SetOut(&out)
	cmd.Cmd().SetArgs([]string{"user@example.com", "--tenant=other-tenant", "--upload-location=mem://", "--token-blacklist-redis-url=redis://" + mr.Addr()})
	c.Assert(cmd.Cmd().Execute(), qt.IsNil, qt.Commentf(out.String()))

	c.Assert(stamped(c, mr, userID), qt.IsTrue)
	c.Assert(out.String(), qt.Contains, "signed out everywhere")
}

// TestCommand_LiveUpdate_TenantMoveRefused verifies that a user who belongs to
// a group is not moved, that the other requested changes are not applied
// either, and that the command lists what blocks the move.
func TestCommand_LiveUpdate_TenantMoveRefused(t *testing.T) {
	c := qt.New(t)

	fs, userID := seededRegistry(c)
	seedSecondTenant(c, fs, "other-tenant")
	seedMembership(c, fs, userID)

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cobraCmd := cmd.Cmd()

	var out bytes.Buffer
	cobraCmd.SetOut(&out)
	cobraCmd.SetArgs([]string{
		"user@example.com",
		"--tenant=other-tenant",
		"--name=Should Not Persist",
		"--upload-location=mem://",
	})

	err := cobraCmd.Execute()
	c.Assert(err, qt.ErrorIs, registry.ErrUserTenantMoveBlocked)
	c.Assert(out.String(), qt.Contains, "Tenant move refused")
	c.Assert(out.String(), qt.Contains, "member of 1 group")

	unchanged := readUser(c, fs, userID)
	c.Assert(unchanged.TenantID, qt.Equals, "test-tenant")
	c.Assert(unchanged.Name, qt.Equals, "Original Name")
}

// TestCommand_DryRun_ReportsTenantMoveCheck verifies that a dry run with
// --tenant says whether the move would be allowed and changes nothing.
func TestCommand_DryRun_ReportsTenantMoveCheck(t *testing.T) {
	c := qt.New(t)

	fs, userID := seededRegistry(c)
	seedSecondTenant(c, fs, "other-tenant")
	seedMembership(c, fs, userID)

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cobraCmd := cmd.Cmd()

	var out bytes.Buffer
	cobraCmd.SetOut(&out)
	cobraCmd.SetArgs([]string{
		"user@example.com",
		"--tenant=other-tenant",
		"--dry-run",
	})

	err := cobraCmd.Execute()
	c.Assert(err, qt.IsNil)
	c.Assert(out.String(), qt.Contains, "Tenant move refused")
	c.Assert(out.String(), qt.Contains, "member of 1 group")

	unchanged := readUser(c, fs, userID)
	c.Assert(unchanged.TenantID, qt.Equals, "test-tenant")
}

// TestCommand_DryRun_ChecksWhatTheMoveChecks verifies that a dry run stops at
// what the live move would stop at, the photo storage included, and changes
// nothing.
func TestCommand_DryRun_ChecksWhatTheMoveChecks(t *testing.T) {
	c := qt.New(t)

	fs, userID := seededRegistry(c)
	seedSecondTenant(c, fs, "other-tenant")
	user := readUser(c, fs, userID)
	user.AvatarPath = new("t/test-tenant/avatars/" + userID + "/1-abcdef012345.jpg")
	_, err := fs.UserRegistry.Update(context.Background(), *user)
	c.Assert(err, qt.IsNil)

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cobraCmd := cmd.Cmd()

	var out bytes.Buffer
	cobraCmd.SetOut(&out)
	cobraCmd.SetArgs([]string{
		"user@example.com",
		"--tenant=other-tenant",
		"--upload-location=mem://",
		"--dry-run",
	})

	err = cobraCmd.Execute()
	c.Assert(err, qt.IsNil)
	c.Assert(out.String(), qt.Contains, "Tenant move check: the move would fail")
	c.Assert(out.String(), qt.Contains, "profile photo")

	unchanged := readUser(c, fs, userID)
	c.Assert(unchanged.TenantID, qt.Equals, "test-tenant")
}

// seedMembership puts the user into a new group of their tenant.
func seedMembership(c *qt.C, fs *registry.FactorySet, userID string) {
	ctx := context.Background()
	group, err := fs.LocationGroupRegistry.Create(ctx, models.LocationGroup{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: "test-tenant"},
		Name:                "Home",
		Slug:                "home-" + userID,
		Status:              models.LocationGroupStatusActive,
		CreatedBy:           userID,
		GroupCurrency:       "USD",
	})
	c.Assert(err, qt.IsNil)
	_, err = fs.GroupMembershipRegistry.Create(ctx, models.GroupMembership{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: "test-tenant"},
		GroupID:             group.ID,
		MemberUserID:        userID,
		Role:                models.GroupRoleOwner,
	})
	c.Assert(err, qt.IsNil)
}

// TestCommand_DryRun_MutatesNothing verifies the dry-run path reports the
// changes but leaves the persisted user untouched.
func TestCommand_DryRun_MutatesNothing(t *testing.T) {
	c := qt.New(t)

	fs, userID := seededRegistry(c)

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cobraCmd := cmd.Cmd()

	var out bytes.Buffer
	cobraCmd.SetOut(&out)
	cobraCmd.SetArgs([]string{
		"user@example.com",
		"--name=Should Not Persist",
		"--dry-run",
	})

	err := cobraCmd.Execute()
	c.Assert(err, qt.IsNil)
	c.Assert(out.String(), qt.Contains, "DRY RUN")

	unchanged := readUser(c, fs, userID)
	c.Assert(unchanged.Name, qt.Equals, "Original Name")
	c.Assert(unchanged.IsActive, qt.IsTrue)
}

// TestCommand_NoFlags_NoChange verifies that running with no field flags makes
// no change and reports that nothing was requested.
func TestCommand_NoFlags_NoChange(t *testing.T) {
	c := qt.New(t)

	fs, userID := seededRegistry(c)

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cobraCmd := cmd.Cmd()

	var out bytes.Buffer
	cobraCmd.SetOut(&out)
	cobraCmd.SetArgs([]string{"user@example.com"})

	err := cobraCmd.Execute()
	c.Assert(err, qt.IsNil)
	c.Assert(out.String(), qt.Contains, "No changes requested")

	unchanged := readUser(c, fs, userID)
	c.Assert(unchanged.Name, qt.Equals, "Original Name")
}

func TestCommand_MemoryDatabaseRejected(t *testing.T) {
	c := qt.New(t)

	cmd := update.New(&shared.DatabaseConfig{DBDSN: "memory://"})
	cobraCmd := cmd.Cmd()

	var out bytes.Buffer
	cobraCmd.SetOut(&out)
	cobraCmd.SetArgs([]string{"user@example.com", "--name=New Name"})

	err := cobraCmd.Execute()
	c.Assert(err, qt.IsNotNil)
	// dbConfig.Validate() rejects non-PostgreSQL DSNs before the command's own
	// explicit memory:// guard is reached, so the operator gets a clear
	// PostgreSQL-only error either way.
	c.Assert(err.Error(), qt.Contains, "only support PostgreSQL")
}

// stamped reports whether the blacklist in mr refuses the user's access
// tokens issued so far.
func stamped(c *qt.C, mr *miniredis.Miniredis, userID string) bool {
	c.Helper()
	client := redis.NewClient(&redis.Options{Addr: mr.Addr()})
	defer func() { _ = client.Close() }()
	_, ok, err := services.NewRedisTokenBlacklister(client).UserBlacklistedSince(context.Background(), userID)
	c.Assert(err, qt.IsNil)
	return ok
}

// With the server's blacklist in Redis, named by the server's own setting,
// deactivating a user stamps them in it as the back office's block does.
func TestCommand_LiveUpdate_DeactivatingStampsTheServersBlacklist(t *testing.T) {
	c := qt.New(t)
	mr := miniredis.RunT(t)
	t.Setenv("INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL", "redis://"+mr.Addr())
	_, userID := seededRegistry(c)

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cmd.Cmd().SetOut(&bytes.Buffer{})
	cmd.Cmd().SetArgs([]string{"user@example.com", "--active=false"})
	c.Assert(cmd.Cmd().Execute(), qt.IsNil)

	c.Assert(stamped(c, mr, userID), qt.IsTrue)
}

// A change that ends no session does not need the blacklist, so one that does
// not answer does not stop it.
func TestCommand_LiveUpdate_RenameDoesNotNeedTheBlacklist(t *testing.T) {
	c := qt.New(t)
	mr := miniredis.RunT(t)
	addr := mr.Addr()
	mr.Close()
	fs, userID := seededRegistry(c)

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cmd.Cmd().SetOut(&bytes.Buffer{})
	cmd.Cmd().SetArgs([]string{"user@example.com", "--name=New Name", "--token-blacklist-redis-url=redis://" + addr})
	c.Assert(cmd.Cmd().Execute(), qt.IsNil)

	c.Assert(readUser(c, fs, userID).Name, qt.Equals, "New Name")
}

// A blacklist that does not answer does not stop a deactivation; the command
// fails afterwards to say the access tokens were not stamped.
func TestCommand_LiveUpdate_UnreachableBlacklistStillDeactivates(t *testing.T) {
	c := qt.New(t)
	mr := miniredis.RunT(t)
	addr := mr.Addr()
	mr.Close()
	fs, userID := seededRegistry(c)

	cmd := update.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cmd.Cmd().SetOut(&bytes.Buffer{})
	cmd.Cmd().SetArgs([]string{"user@example.com", "--active=false", "--token-blacklist-redis-url=redis://" + addr})
	err := cmd.Cmd().Execute()

	c.Assert(err, qt.ErrorIs, tokenblacklist.ErrUnreachable)
	c.Assert(readUser(c, fs, userID).IsActive, qt.IsFalse)
}
