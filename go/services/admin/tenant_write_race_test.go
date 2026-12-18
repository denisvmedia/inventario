package admin_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services/admin"
)

// changeAfterRead is a tenant registry that runs change once, right after the
// next Get returns: between a tenant write's read of the row and its write.
type changeAfterRead struct {
	registry.TenantRegistry
	change func()
}

func (r *changeAfterRead) Get(ctx context.Context, id string) (*models.Tenant, error) {
	tenant, err := r.TenantRegistry.Get(ctx, id)
	if change := r.change; change != nil {
		r.change = nil
		change()
	}
	return tenant, err
}

// changeAfterNextRead makes the next tenant read of env's service run change
// before the caller gets the row.
func (e *sessionEnv) changeAfterNextRead(change func()) {
	racing, ok := e.fs.TenantRegistry.(*changeAfterRead)
	if !ok {
		racing = &changeAfterRead{TenantRegistry: e.fs.TenantRegistry}
		e.fs.TenantRegistry = racing
	}
	racing.change = change
}

func TestService_UpdateTenant_KeepsASuspensionMadeAfterItsRead(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	env := newSessionEnv(c)

	env.changeAfterNextRead(func() {
		_, err := env.svc.SuspendTenant(ctx, env.tenant.ID)
		c.Assert(err, qt.IsNil)
	})
	updated, err := env.svc.UpdateTenant(ctx, env.tenant.ID, admin.TenantUpdateRequest{Name: new("Acme Inc")})
	c.Assert(err, qt.IsNil)
	c.Assert(updated.Status, qt.Equals, models.TenantStatusSuspended)

	stored, err := env.fs.TenantRegistry.Get(ctx, env.tenant.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.Status, qt.Equals, models.TenantStatusSuspended)
	c.Assert(stored.Name, qt.Equals, "Acme Inc")
}

func TestService_SuspendTenant_KeepsAnEditMadeAfterItsRead(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	env := newSessionEnv(c)

	env.changeAfterNextRead(func() {
		_, err := env.svc.UpdateTenant(ctx, env.tenant.ID, admin.TenantUpdateRequest{
			Name:   new("Acme Inc"),
			Domain: new("inventory.acme.test"),
		})
		c.Assert(err, qt.IsNil)
	})
	suspended, err := env.svc.SuspendTenant(ctx, env.tenant.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(suspended.Name, qt.Equals, "Acme Inc")

	stored, err := env.fs.TenantRegistry.Get(ctx, env.tenant.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.Status, qt.Equals, models.TenantStatusSuspended)
	c.Assert(stored.Name, qt.Equals, "Acme Inc")
	c.Assert(stored.Domain, qt.DeepEquals, new("inventory.acme.test"))
}

// A suspension that reads an already suspended tenant still writes the
// status, so a reactivation made since its read does not outlast it.
func TestService_SuspendTenant_OutlastsAReactivationMadeAfterItsRead(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	env := newSessionEnv(c)
	_, err := env.svc.SuspendTenant(ctx, env.tenant.ID)
	c.Assert(err, qt.IsNil)

	env.changeAfterNextRead(func() {
		_, err := env.svc.ReactivateTenant(ctx, env.tenant.ID)
		c.Assert(err, qt.IsNil)
	})
	_, err = env.svc.SuspendTenant(ctx, env.tenant.ID)
	c.Assert(err, qt.IsNil)

	stored, err := env.fs.TenantRegistry.Get(ctx, env.tenant.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.Status, qt.Equals, models.TenantStatusSuspended)
}

// A status other than active ends the sessions whatever the status was when
// the update read the tenant: a user who signed in after a reactivation made
// since that read is signed out too.
func TestService_UpdateTenant_StatusEndsSessionsStartedAfterItsRead(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	env := newSessionEnv(c)
	_, err := env.svc.SuspendTenant(ctx, env.tenant.ID)
	c.Assert(err, qt.IsNil)

	var newcomer *models.User
	env.changeAfterNextRead(func() {
		_, err := env.svc.ReactivateTenant(ctx, env.tenant.ID)
		c.Assert(err, qt.IsNil)
		newcomer = env.seedSignedInUser(c, env.tenant.ID, "cy@acme.test")
	})
	_, err = env.svc.UpdateTenant(ctx, env.tenant.ID, admin.TenantUpdateRequest{Status: new(models.TenantStatusInactive)})
	c.Assert(err, qt.IsNil)

	c.Assert(env.signedIn(c, newcomer), qt.IsFalse)
	c.Assert(env.signedIn(c, env.outsider), qt.IsTrue)
}
