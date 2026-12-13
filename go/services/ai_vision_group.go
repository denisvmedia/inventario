package services

import (
	"context"
	"encoding/json"
	"errors"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/internal/aivision"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// The group level of the AI scan settings (#3169). A group admin may give
// the group its own mode and providers, stored in the group's settings under
// AIVisionSettingsKey, the API keys encrypted as a tenant's are. They replace
// the tenant's setting for scans in the group while the tenant allows its
// groups to set their own (TenantAIVision.GroupsAllowed) and the service has
// a group registry. In inherit mode the group uses the tenant's setting.

// loadGroup reads the group's own AI settings.
func (s *AIVisionSettingsService) loadGroup(ctx context.Context, groupID string) (TenantAIVision, error) {
	group, err := s.groups.Get(ctx, groupID)
	if err != nil {
		return TenantAIVision{}, err
	}
	return decodeTenantAIVision(models.TenantSettings(group.Settings))
}

// groupsAllowed reads the tenant's settings and reports whether its groups
// may set their own providers.
func (s *AIVisionSettingsService) groupsAllowed(ctx context.Context, tenantID string) (TenantAIVision, bool, error) {
	stored, err := s.load(ctx, tenantID)
	if err != nil {
		return TenantAIVision{}, false, err
	}
	return stored, stored.GroupsAllowed && s.groups != nil, nil
}

// GroupGet returns the group's own AI settings for its admin, with what a
// scan in the group uses now and what the organization's setting gives it.
// The tenant's providers themselves are not shown.
func (s *AIVisionSettingsService) GroupGet(ctx context.Context, tenantID, groupID string) (*GroupAIVisionView, error) {
	if s.groups == nil {
		return nil, errxtrace.Classify(ErrAIVisionGroupsNotAllowed)
	}
	tenantStored, allowed, tenantErr := s.groupsAllowed(ctx, tenantID)
	if tenantErr != nil && !errors.Is(tenantErr, ErrAIVisionSettingsUnreadable) {
		return nil, tenantErr
	}
	// Unreadable tenant settings give the group nothing to inherit.
	group, err := s.groups.Get(ctx, groupID)
	if err != nil {
		return nil, err
	}
	stored, decodeErr := decodeTenantAIVision(models.TenantSettings(group.Settings))
	if errors.Is(decodeErr, ErrAIVisionSettingsUnreadable) {
		stored = TenantAIVision{Mode: AIVisionModeCustom, Revision: storedRevision(models.TenantSettings(group.Settings))}
	} else if decodeErr != nil {
		return nil, decodeErr
	}
	inherited := AIVisionSourceNone
	if tenantErr == nil {
		_, inherited = s.resolve(ctx, tenantID, tenantStored)
	}
	view := &GroupAIVisionView{
		Revision:        stored.Revision,
		Mode:            stored.effectiveMode(),
		Allowed:         allowed,
		InheritedSource: inherited,
		Providers:       providerViews(stored.Providers),
	}
	_, view.Source, err = s.Providers(ctx, tenantID, groupID)
	if err != nil {
		view.Source = AIVisionSourceNone
	}
	return view, nil
}

// GroupPut replaces the group's own mode and providers, as Put does for a
// tenant. It is refused with ErrAIVisionGroupsNotAllowed while the tenant
// does not allow it.
func (s *AIVisionSettingsService) GroupPut(ctx context.Context, tenantID, groupID string, revision int, mode string, in []TenantAIProviderInput) (*GroupAIVisionView, error) {
	if err := s.requireGroupsAllowed(ctx, tenantID); err != nil {
		return nil, err
	}
	group, err := s.groups.Get(ctx, groupID)
	if err != nil {
		return nil, err
	}
	stored, _ := decodeTenantAIVision(models.TenantSettings(group.Settings))
	next, err := s.prepareAll(ctx, revision, mode, in, stored)
	if err != nil {
		return nil, err
	}
	raw, err := json.Marshal(next)
	if err != nil {
		return nil, errxtrace.Wrap("marshal group AI vision settings", err)
	}
	err = s.groups.SetSettingsKey(ctx, groupID, AIVisionSettingsKey, raw, &revision)
	if errors.Is(err, registry.ErrSettingsConflict) {
		return nil, errxtrace.Classify(ErrAIVisionConflict)
	}
	if err != nil {
		return nil, err
	}
	return s.GroupGet(ctx, tenantID, groupID)
}

// GroupTest sends a small scan through one provider of the group, as Test
// does for a tenant.
func (s *AIVisionSettingsService) GroupTest(ctx context.Context, tenantID, groupID string, in TenantAIProviderInput) error {
	stored, err := s.groupStoredForEdit(ctx, tenantID, groupID)
	if err != nil {
		return err
	}
	return s.test(ctx, in, stored)
}

// GroupModels lists the models of one provider of the group, as Models does
// for a tenant.
func (s *AIVisionSettingsService) GroupModels(ctx context.Context, tenantID, groupID string, in TenantAIProviderInput) ([]aivision.ModelInfo, error) {
	stored, err := s.groupStoredForEdit(ctx, tenantID, groupID)
	if err != nil {
		return nil, err
	}
	return s.models(ctx, in, stored)
}

func (s *AIVisionSettingsService) groupStoredForEdit(ctx context.Context, tenantID, groupID string) (TenantAIVision, error) {
	if err := s.requireGroupsAllowed(ctx, tenantID); err != nil {
		return TenantAIVision{}, err
	}
	group, err := s.groups.Get(ctx, groupID)
	if err != nil {
		return TenantAIVision{}, err
	}
	stored, _ := decodeTenantAIVision(models.TenantSettings(group.Settings))
	return stored, nil
}

func (s *AIVisionSettingsService) requireGroupsAllowed(ctx context.Context, tenantID string) error {
	_, allowed, err := s.groupsAllowed(ctx, tenantID)
	if err != nil {
		return err
	}
	if !allowed {
		return errxtrace.Classify(ErrAIVisionGroupsNotAllowed, errx.Attrs("tenant_id", tenantID))
	}
	return nil
}
