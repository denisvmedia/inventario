package services_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
)

// groupEnv adds a group of the tenant and a service with the group level on.
type groupEnv struct {
	*aiSettingsEnv
	groups  *memory.LocationGroupRegistry
	groupID string
	svc     *services.AIVisionSettingsService
	server  *fakeVisionProvider
}

func newGroupEnv(c *qt.C) *groupEnv {
	env := newAISettingsEnv(c)
	groups := memory.NewLocationGroupRegistry()
	group, err := groups.Create(context.Background(), models.LocationGroup{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: env.tenantID},
		Slug:                "group-slug-0123456789abcdef",
		Name:                "G",
		Status:              models.LocationGroupStatusActive,
		CreatedBy:           "user-1",
		GroupCurrency:       "EUR",
	})
	c.Assert(err, qt.IsNil)
	server := &fakeVisionProvider{name: "anthropic", model: "server-model"}
	svc := env.service(server, services.AIVisionSettingsConfig{})
	svc.SetGroupRegistry(groups)
	return &groupEnv{aiSettingsEnv: env, groups: groups, groupID: group.ID, svc: svc, server: server}
}

func (e *groupEnv) allowGroups(c *qt.C, allowed bool) {
	view, err := e.svc.Get(context.Background(), e.tenantID)
	c.Assert(err, qt.IsNil)
	_, err = e.svc.Put(context.Background(), e.tenantID, view.Revision, view.Mode, nil, &allowed)
	c.Assert(err, qt.IsNil)
}

func providerModels(c *qt.C, svc *services.AIVisionSettingsService, tenantID, groupID string) ([]string, string) {
	providers, source, err := svc.Providers(context.Background(), tenantID, groupID)
	c.Assert(err, qt.IsNil)
	out := make([]string, 0, len(providers))
	for _, p := range providers {
		out = append(out, p.Model())
	}
	return out, source
}

func TestAIVisionGroup_RefusedUntilTheTenantAllowsIt(t *testing.T) {
	c := qt.New(t)
	env := newGroupEnv(c)
	ctx := context.Background()

	view, err := env.svc.GroupGet(ctx, env.tenantID, env.groupID)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Allowed, qt.IsFalse)
	c.Assert(view.Mode, qt.Equals, services.AIVisionModeInherit)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceServer)
	c.Assert(view.InheritedSource, qt.Equals, services.AIVisionSourceServer)

	_, err = env.svc.GroupPut(ctx, env.tenantID, env.groupID, 0, services.AIVisionModeOff, nil)
	c.Assert(err, qt.ErrorIs, services.ErrAIVisionGroupsNotAllowed)
	err = env.svc.GroupTest(ctx, env.tenantID, env.groupID, services.TenantAIProviderInput{Kind: "anthropic", Model: "m", APIKey: "sk-ant-x"})
	c.Assert(err, qt.ErrorIs, services.ErrAIVisionGroupsNotAllowed)
	_, err = env.svc.GroupModels(ctx, env.tenantID, env.groupID, services.TenantAIProviderInput{Kind: "anthropic", APIKey: "sk-ant-x"})
	c.Assert(err, qt.ErrorIs, services.ErrAIVisionGroupsNotAllowed)
}

func TestAIVisionGroup_OverridesTheTenant(t *testing.T) {
	c := qt.New(t)
	env := newGroupEnv(c)
	ctx := context.Background()
	env.allowGroups(c, true)

	// Inherit: the tenant's setting (here the server's provider).
	got, source := providerModels(c, env.svc, env.tenantID, env.groupID)
	c.Assert(source, qt.Equals, services.AIVisionSourceServer)
	c.Assert(got, qt.DeepEquals, []string{"server-model"})

	// Custom: the group's providers, in order, also over a tenant that is off.
	tenantView, err := env.svc.Get(ctx, env.tenantID)
	c.Assert(err, qt.IsNil)
	_, err = env.svc.Put(ctx, env.tenantID, tenantView.Revision, services.AIVisionModeOff, nil, nil)
	c.Assert(err, qt.IsNil)
	view, err := env.svc.GroupPut(ctx, env.tenantID, env.groupID, 0, services.AIVisionModeCustom, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "group-first", APIKey: "sk-ant-group-1"},
		{Kind: "openai", Model: "group-second", APIKey: "sk-openai-group-2"},
	})
	c.Assert(err, qt.IsNil)
	c.Assert(view.Allowed, qt.IsTrue)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceGroup)
	c.Assert(view.InheritedSource, qt.Equals, services.AIVisionSourceOff)
	c.Assert(view.Providers, qt.HasLen, 2)
	c.Assert(view.Providers[0].APIKeyHint, qt.Equals, "up-1")
	got, source = providerModels(c, env.svc, env.tenantID, env.groupID)
	c.Assert(source, qt.Equals, services.AIVisionSourceGroup)
	c.Assert(got, qt.DeepEquals, []string{"group-first", "group-second"})

	// Outside the group the tenant's setting still applies.
	got, source = providerModels(c, env.svc, env.tenantID, "")
	c.Assert(source, qt.Equals, services.AIVisionSourceOff)
	c.Assert(got, qt.HasLen, 0)

	// Off in the group, while the tenant has the server's provider again.
	tenantView, err = env.svc.Get(ctx, env.tenantID)
	c.Assert(err, qt.IsNil)
	_, err = env.svc.Put(ctx, env.tenantID, tenantView.Revision, services.AIVisionModeInherit, nil, nil)
	c.Assert(err, qt.IsNil)
	_, err = env.svc.GroupPut(ctx, env.tenantID, env.groupID, view.Revision, services.AIVisionModeOff, []services.TenantAIProviderInput{
		{ID: view.Providers[0].ID, Kind: "anthropic", Model: "group-first"},
	})
	c.Assert(err, qt.IsNil)
	c.Assert(env.svc.EnabledFor(ctx, env.tenantID, env.groupID), qt.IsFalse)
	c.Assert(env.svc.EnabledFor(ctx, env.tenantID, ""), qt.IsTrue)
	_, source = providerModels(c, env.svc, env.tenantID, env.groupID)
	c.Assert(source, qt.Equals, services.AIVisionSourceGroupOff)
}

func TestAIVisionGroup_IgnoredOnceTheTenantDisallowsIt(t *testing.T) {
	c := qt.New(t)
	env := newGroupEnv(c)
	ctx := context.Background()
	env.allowGroups(c, true)
	_, err := env.svc.GroupPut(ctx, env.tenantID, env.groupID, 0, services.AIVisionModeOff, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(env.svc.EnabledFor(ctx, env.tenantID, env.groupID), qt.IsFalse)

	env.allowGroups(c, false)
	// The group's settings are kept but not used.
	c.Assert(env.svc.EnabledFor(ctx, env.tenantID, env.groupID), qt.IsTrue)
	view, err := env.svc.GroupGet(ctx, env.tenantID, env.groupID)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Allowed, qt.IsFalse)
	c.Assert(view.Mode, qt.Equals, services.AIVisionModeOff)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceServer)

	// The tenant's allowance survives a tenant save that does not name it.
	env.allowGroups(c, true)
	tenantView, err := env.svc.Get(ctx, env.tenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(tenantView.GroupsAllowed, qt.IsTrue)
	_, err = env.svc.Put(ctx, env.tenantID, tenantView.Revision, services.AIVisionModeInherit, nil, nil)
	c.Assert(err, qt.IsNil)
	tenantView, err = env.svc.Get(ctx, env.tenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(tenantView.GroupsAllowed, qt.IsTrue)
}

func TestAIVisionGroup_StaleSaveConflicts(t *testing.T) {
	c := qt.New(t)
	env := newGroupEnv(c)
	ctx := context.Background()
	env.allowGroups(c, true)
	_, err := env.svc.GroupPut(ctx, env.tenantID, env.groupID, 0, services.AIVisionModeOff, nil)
	c.Assert(err, qt.IsNil)
	_, err = env.svc.GroupPut(ctx, env.tenantID, env.groupID, 0, services.AIVisionModeInherit, nil)
	c.Assert(err, qt.ErrorIs, services.ErrAIVisionConflict)
}

func TestAIVisionGroup_KeysStayInTheirGroup(t *testing.T) {
	c := qt.New(t)
	env := newGroupEnv(c)
	ctx := context.Background()
	env.allowGroups(c, true)
	tenantView, err := env.svc.Get(ctx, env.tenantID)
	c.Assert(err, qt.IsNil)
	tenantView, err = env.svc.Put(ctx, env.tenantID, tenantView.Revision, services.AIVisionModeCustom, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "tenant-model", APIKey: "sk-ant-tenant"},
	}, nil)
	c.Assert(err, qt.IsNil)

	// A group entry naming the tenant's entry id without a key does not get
	// the tenant's key.
	_, err = env.svc.GroupPut(ctx, env.tenantID, env.groupID, 0, services.AIVisionModeCustom, []services.TenantAIProviderInput{
		{ID: tenantView.Providers[0].ID, Kind: "anthropic", Model: "m"},
	})
	pe := &services.AIVisionProviderError{}
	c.Assert(err, qt.ErrorAs, &pe)
	c.Assert(pe.Reason, qt.Equals, "key_required")
}

func TestAIVisionGroup_ScanUsesTheGroupOfTheContext(t *testing.T) {
	c := qt.New(t)
	env := newGroupEnv(c)
	ctx := context.Background()
	env.allowGroups(c, true)
	_, err := env.svc.GroupPut(ctx, env.tenantID, env.groupID, 0, services.AIVisionModeOff, nil)
	c.Assert(err, qt.IsNil)

	scan := services.NewCommodityScanService(env.server, memory.NewCommodityScanAuditRegistry(), services.CommodityScanConfig{MaxPhotos: 5, MaxPhotoBytes: 1024})
	scan.SetProviderResolver(env.svc)
	group, err := env.groups.Get(ctx, env.groupID)
	c.Assert(err, qt.IsNil)
	inGroup := appctx.WithGroup(ctx, group)

	c.Assert(scan.EnabledFor(inGroup, env.tenantID), qt.IsFalse)
	c.Assert(scan.EnabledFor(ctx, env.tenantID), qt.IsTrue)
	_, err = scan.Scan(inGroup, env.tenantID, "user-1", newScanInput(jpegPhoto("a.jpg", 64)))
	c.Assert(err, qt.ErrorIs, services.ErrScanProviderDisabled)
	c.Assert(env.server.calls, qt.Equals, 0)
}

func TestAIVisionGroup_NothingToInheritFromUnreadableTenantSettings(t *testing.T) {
	c := qt.New(t)
	env := newGroupEnv(c)
	ctx := context.Background()
	tenant, err := env.tenants.Get(ctx, env.tenantID)
	c.Assert(err, qt.IsNil)
	tenant.Settings[services.AIVisionSettingsKey] = map[string]any{"providers": "not a list"}
	_, err = env.tenants.Update(ctx, *tenant)
	c.Assert(err, qt.IsNil)

	view, err := env.svc.GroupGet(ctx, env.tenantID, env.groupID)
	c.Assert(err, qt.IsNil)
	c.Assert(view.InheritedSource, qt.Equals, services.AIVisionSourceNone)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceNone)
}
