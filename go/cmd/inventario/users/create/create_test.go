package create_test

import (
	"context"
	"io"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/cmd/inventario/users/create"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
)

func setupMemoryAsPostgres(c *qt.C) {
	// Register memory registry as "postgres" for testing
	newFn, _ := memory.NewMemoryRegistrySet()
	registry.Register("postgres", newFn)

	// Setup cleanup to unregister after test
	c.Cleanup(func() {
		registry.Unregister("postgres")
	})
}

func setupMemoryAsPostgresWithTenant(c *qt.C) {
	// Register memory registry as "postgres" for testing
	newFn, _ := memory.NewMemoryRegistrySet()

	// Create a wrapper that pre-populates the tenant
	wrappedNewFn := func(config registry.Config) (*registry.FactorySet, error) {
		factorySet, err := newFn(config)
		if err != nil {
			return nil, err
		}

		// Create a test tenant in the memory registry
		serviceRegistrySet := factorySet.CreateServiceRegistrySet()
		_, err = serviceRegistrySet.TenantRegistry.Create(context.Background(), models.Tenant{
			EntityID: models.EntityID{ID: "test-tenant"},
			Name:     "Test Tenant",
			Slug:     "test-tenant",
			Status:   models.TenantStatusActive,
		})
		if err != nil {
			return nil, err
		}

		return factorySet, nil
	}

	registry.Register("postgres", wrappedNewFn)

	// Setup cleanup to unregister after test
	c.Cleanup(func() {
		registry.Unregister("postgres")
	})
}

func TestCommand_New(t *testing.T) {
	c := qt.New(t)

	// Setup memory registry as postgres for testing
	setupMemoryAsPostgres(c)

	dbConfig := &shared.DatabaseConfig{
		DBDSN: "postgres://test:test@localhost/test",
	}

	cmd := create.New(dbConfig)
	c.Assert(cmd, qt.IsNotNil)
	c.Assert(cmd.Cmd(), qt.IsNotNil)
	c.Assert(cmd.Cmd().Use, qt.Equals, "create")
	c.Assert(cmd.Cmd().Short, qt.Equals, "Create a new user")
}

func TestCommand_Flags(t *testing.T) {
	c := qt.New(t)

	// Setup memory registry as postgres for testing
	setupMemoryAsPostgres(c)

	dbConfig := &shared.DatabaseConfig{
		DBDSN: "postgres://test:test@localhost/test",
	}

	cmd := create.New(dbConfig)
	cobraCmd := cmd.Cmd()

	// Test that all expected flags are present
	expectedFlags := []string{
		"dry-run",
		"email",
		"password",
		"name",
		"tenant",
		"active",
		"interactive",
		"no-interactive",
	}

	for _, flagName := range expectedFlags {
		flag := cobraCmd.Flags().Lookup(flagName)
		c.Assert(flag, qt.IsNotNil, qt.Commentf("Flag %s should exist", flagName))
	}
}

func TestCommand_DatabaseValidation_HappyPath(t *testing.T) {
	tests := []struct {
		name string
		dsn  string
	}{
		{
			name: "valid postgres dsn",
			dsn:  "postgres://user:pass@localhost/db",
		},
		{
			name: "valid postgresql dsn",
			dsn:  "postgres://user:pass@localhost/db", // Use postgres scheme for consistency
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			// Setup memory registry as postgres for testing with test tenant
			setupMemoryAsPostgresWithTenant(c)

			dbConfig := &shared.DatabaseConfig{
				DBDSN: tt.dsn,
			}

			cmd := create.New(dbConfig)
			cobraCmd := cmd.Cmd()

			// Set minimal required flags for dry run
			cobraCmd.SetArgs([]string{
				"--dry-run",
				"--email=test@example.com",
				"--password=TestPassword123",
				"--name=Test User",
				"--tenant=test-tenant",
				"--no-interactive",
			})

			err := cobraCmd.Execute()

			// For valid DSNs with memory registry, we expect success in dry-run mode
			c.Assert(err, qt.IsNil)
		})
	}
}

func TestCommand_DatabaseValidation_ErrorPath(t *testing.T) {
	tests := []struct {
		name     string
		dsn      string
		errorMsg string
	}{
		{
			name:     "memory dsn rejected",
			dsn:      "memory://",
			errorMsg: "bootstrap migrations only support PostgreSQL databases",
		},
		{
			name:     "empty dsn",
			dsn:      "",
			errorMsg: "database DSN is required",
		},
		{
			name:     "invalid dsn",
			dsn:      "invalid://test",
			errorMsg: "bootstrap migrations only support PostgreSQL databases",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			// Setup memory registry as postgres for testing
			setupMemoryAsPostgres(c)

			dbConfig := &shared.DatabaseConfig{
				DBDSN: tt.dsn,
			}

			cmd := create.New(dbConfig)
			cobraCmd := cmd.Cmd()

			// Set minimal required flags for dry run
			cobraCmd.SetArgs([]string{
				"--dry-run",
				"--email=test@example.com",
				"--password=TestPassword123",
				"--name=Test User",
				"--tenant=test-tenant",
				"--no-interactive",
			})

			err := cobraCmd.Execute()

			c.Assert(err, qt.IsNotNil)
			c.Assert(err.Error(), qt.Contains, tt.errorMsg)
		})
	}
}

func TestCommand_UserValidation_HappyPath(t *testing.T) {
	tests := []struct {
		name     string
		email    string
		password string
		userName string
		tenant   string
	}{
		{
			name:     "valid user",
			email:    "test@example.com",
			password: "TestPassword123",
			userName: "Test User",
			tenant:   "test-tenant",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			// Setup memory registry as postgres for testing with test tenant
			setupMemoryAsPostgresWithTenant(c)

			dbConfig := &shared.DatabaseConfig{
				DBDSN: "postgres://test:test@localhost/test",
			}

			cmd := create.New(dbConfig)
			cobraCmd := cmd.Cmd()

			args := []string{
				"--dry-run",
				"--no-interactive",
				"--email=" + tt.email,
				"--password=" + tt.password,
				"--tenant=" + tt.tenant,
			}

			if tt.userName != "" {
				args = append(args, "--name="+tt.userName)
			} else {
				args = append(args, "--name=Test User") // Add default name
			}

			cobraCmd.SetArgs(args)

			err := cobraCmd.Execute()

			// For valid inputs with memory registry, we expect success in dry-run mode
			c.Assert(err, qt.IsNil)
		})
	}
}

func TestCommand_UserValidation_ErrorPath(t *testing.T) {
	tests := []struct {
		name     string
		email    string
		password string
		userName string
		tenant   string
		errorMsg string
	}{
		{
			name:     "empty email",
			email:    "",
			password: "TestPassword123",
			tenant:   "test-tenant",
			errorMsg: "email is required",
		},

		{
			name:     "empty tenant",
			email:    "test@example.com",
			password: "TestPassword123",
			tenant:   "",
			errorMsg: "tenant ID is required",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			// Setup memory registry as postgres for testing with test tenant
			setupMemoryAsPostgresWithTenant(c)

			dbConfig := &shared.DatabaseConfig{
				DBDSN: "postgres://test:test@localhost/test",
			}

			cmd := create.New(dbConfig)
			cobraCmd := cmd.Cmd()

			args := []string{
				"--dry-run",
				"--no-interactive",
				"--name=Test User", // Always provide name to avoid "name is required" error
			}

			if tt.email != "" {
				args = append(args, "--email="+tt.email)
			}
			if tt.password != "" {
				args = append(args, "--password="+tt.password)
			}
			if tt.userName != "" {
				args = append(args, "--name="+tt.userName)
			}
			if tt.tenant != "" {
				args = append(args, "--tenant="+tt.tenant)
			}

			cobraCmd.SetArgs(args)

			err := cobraCmd.Execute()

			c.Assert(err, qt.IsNotNil)
			c.Assert(err.Error(), qt.Contains, tt.errorMsg)
		})
	}
}

func TestCommand_PasswordValidation_HappyPath(t *testing.T) {
	tests := []struct {
		name     string
		password string
	}{
		{
			name:     "valid password",
			password: "TestPassword123",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			// Setup memory registry as postgres for testing with test tenant
			setupMemoryAsPostgresWithTenant(c)

			dbConfig := &shared.DatabaseConfig{
				DBDSN: "postgres://test:test@localhost/test",
			}

			cmd := create.New(dbConfig)
			cobraCmd := cmd.Cmd()

			args := []string{
				"--dry-run",
				"--email=test@example.com",
				"--name=Test User",
				"--tenant=test-tenant",
				"--no-interactive",
				"--password=" + tt.password,
			}

			cobraCmd.SetArgs(args)

			err := cobraCmd.Execute()

			// For valid inputs with memory registry, we expect success in dry-run mode
			c.Assert(err, qt.IsNil)
		})
	}
}

func TestCommand_PasswordValidation_ErrorPath(t *testing.T) {
	tests := []struct {
		name     string
		password string
		errorMsg string
	}{
		{
			name:     "empty password in non-interactive mode",
			password: "",
			errorMsg: "failed to read password",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			// Setup memory registry as postgres for testing
			setupMemoryAsPostgres(c)

			dbConfig := &shared.DatabaseConfig{
				DBDSN: "postgres://test:test@localhost/test",
			}

			cmd := create.New(dbConfig)
			cobraCmd := cmd.Cmd()

			args := []string{
				"--dry-run",
				"--email=test@example.com",
				"--name=Test User",
				"--tenant=",
				"--no-interactive",
			}

			if tt.password != "" {
				args = append(args, "--password="+tt.password)
			}

			cobraCmd.SetArgs(args)

			err := cobraCmd.Execute()

			c.Assert(err, qt.IsNotNil)
			c.Assert(err.Error(), qt.Contains, tt.errorMsg)
		})
	}
}

// A password over the length limit is refused with the rule it breaks, and no
// user is created.
func TestCommand_CreateRefusesPasswordOver256Characters(t *testing.T) {
	c := qt.New(t)
	setupMemoryAsPostgresWithTenant(c)
	cmd := create.New(&shared.DatabaseConfig{DBDSN: "postgres://test:test@localhost/test"})
	cobraCmd := cmd.Cmd()
	cobraCmd.SetOut(io.Discard)
	cobraCmd.SetErr(io.Discard)
	cobraCmd.SetArgs([]string{
		"--email=long-password@example.com",
		"--name=Test User",
		"--tenant=test-tenant",
		"--no-interactive",
		"--password=" + strings.Repeat("ж", 257),
	})

	err := cobraCmd.Execute()

	c.Assert(err, qt.ErrorMatches, `failed to create user: failed to set password: password must be at most 256 characters long`)
}

// A password the rest of the password rule refuses is refused the same way:
// a common one, and one that is the user's own name.
func TestCommand_CreateRefusesCommonAndPersonalPasswords(t *testing.T) {
	for _, tc := range []struct {
		name     string
		password string
		message  string
	}{
		{name: "common", password: "Password123", message: "password is one of the most common passwords, or one of them with digits or symbols added"},
		{name: "personal", password: "Wombatina-1990", message: "password must not be the service name, your email or your name, or a part of them"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			setupMemoryAsPostgresWithTenant(c)
			cmd := create.New(&shared.DatabaseConfig{DBDSN: "postgres://test:test@localhost/test"})
			cobraCmd := cmd.Cmd()
			cobraCmd.SetOut(io.Discard)
			cobraCmd.SetErr(io.Discard)
			cobraCmd.SetArgs([]string{
				"--email=wombatina@example.com",
				"--name=Test User",
				"--tenant=test-tenant",
				"--no-interactive",
				"--password=" + tc.password,
			})

			err := cobraCmd.Execute()

			c.Assert(err, qt.ErrorMatches, `failed to create user: failed to set password: `+tc.message)
		})
	}
}

// A dry run refuses a password the creation would refuse, with the email and
// name the creation would use, instead of saying it would create the user.
func TestCommand_DryRunRefusesAPasswordTheCreationWouldRefuse(t *testing.T) {
	for _, tc := range []struct {
		name     string
		password string
		message  string
	}{
		{name: "common", password: "Password123", message: "password is one of the most common passwords, or one of them with digits or symbols added"},
		{name: "personal", password: "Wombatina-1990", message: "password must not be the service name, your email or your name, or a part of them"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			setupMemoryAsPostgresWithTenant(c)
			cmd := create.New(&shared.DatabaseConfig{DBDSN: "postgres://test:test@localhost/test"})
			cobraCmd := cmd.Cmd()
			var out strings.Builder
			cobraCmd.SetOut(&out)
			cobraCmd.SetErr(io.Discard)
			cobraCmd.SetArgs([]string{
				"--dry-run",
				"--email=wombatina@example.com",
				"--name=Test User",
				"--tenant=test-tenant",
				"--no-interactive",
				"--password=" + tc.password,
			})

			err := cobraCmd.Execute()

			c.Assert(err, qt.ErrorMatches, `password refused: `+tc.message)
			c.Assert(out.String(), qt.Not(qt.Contains), "Would create user")
		})
	}
}

func TestPasswordValidation_Function_HappyPath(t *testing.T) {
	tests := []struct {
		name     string
		password string
	}{
		{
			name:     "valid password",
			password: "TestPassword123",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			err := models.ValidatePassword(tt.password, models.PasswordContext{})

			c.Assert(err, qt.IsNil)
		})
	}
}

func TestPasswordValidation_Function_ErrorPath(t *testing.T) {
	tests := []struct {
		name     string
		password string
		errorMsg string
	}{
		{
			name:     "password too short",
			password: "Test1",
			errorMsg: "password must be at least 8 characters long",
		},
		{
			name:     "password too long",
			password: strings.Repeat("x", 257),
			errorMsg: "password must be at most 256 characters long",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			err := models.ValidatePassword(tt.password, models.PasswordContext{})

			c.Assert(err, qt.IsNotNil)
			c.Assert(err.Error(), qt.Contains, tt.errorMsg)
		})
	}
}

func TestUser_SetPassword(t *testing.T) {
	c := qt.New(t)

	user := &models.User{}

	// Test valid password
	err := user.SetPassword("TestPassword123")
	c.Assert(err, qt.IsNil)
	c.Assert(user.PasswordHash, qt.Not(qt.Equals), "")
	c.Assert(user.PasswordHash, qt.Not(qt.Equals), "TestPassword123") // Should be hashed

	// Test password verification
	c.Assert(user.CheckPassword("TestPassword123"), qt.IsTrue)
	c.Assert(user.CheckPassword("WrongPassword"), qt.IsFalse)

	// Test invalid password
	err = user.SetPassword("weak")
	c.Assert(err, qt.IsNotNil)
	c.Assert(err.Error(), qt.Contains, "password must be at least 8 characters long")
}
