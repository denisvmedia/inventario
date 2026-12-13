package apiserver

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/go-chi/render"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/internal/aivision"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/services"
)

// Audit actions of a group's AI scan settings (#3169).
const (
	AuditActionGroupAIVisionUpdate = "group_ai_vision_update"
	AuditActionGroupAIVisionTest   = "group_ai_vision_test"
	AuditActionGroupAIVisionModels = "group_ai_vision_models"
)

// GroupAIVisionNotAllowedCode is the code of a 403 for a change while the
// organization does not let its groups set their own AI providers.
const GroupAIVisionNotAllowedCode = "group.ai_providers_not_allowed"

// GroupAIVisionRequest replaces a group's own AI scan settings. Leave
// api_key empty to keep the stored key of the entry with the same id.
type GroupAIVisionRequest struct {
	// Revision is the revision the form was loaded with (GET .revision).
	Revision int `json:"revision"`
	// Mode is inherit (the organization's setting), custom (the providers
	// below) or off (no AI scanning in this group).
	Mode      string                         `json:"mode"`
	Providers []AdminTenantAIProviderRequest `json:"providers"`
}

// GroupAIVisionResponse wraps a group's AI scan settings.
type GroupAIVisionResponse struct {
	Data services.GroupAIVisionView `json:"data"`
}

// Render implements render.Renderer.
func (*GroupAIVisionResponse) Render(_ http.ResponseWriter, r *http.Request) error {
	render.Status(r, http.StatusOK)
	return nil
}

// getGroupAIVision returns the group's own AI scan settings.
//
// @Summary Get a group's AI scan providers
// @Description Returns the group's own AI photo scan mode and providers, and whether the organization lets groups set them (allowed).
// @Description source is what a scan in the group uses now; inherited_source is what the organization's setting gives the group.
// @Description API keys are never returned: only whether one is set and its last four characters. The organization's own providers are not shown. Requires group admin role.
// @Tags groups
// @Produce json
// @Param groupID path string true "Group ID"
// @Success 200 {object} GroupAIVisionResponse "OK"
// @Failure 403 {object} jsonapi.Errors "Forbidden - the server turned tenant and group providers off (admin.tenant.ai_providers_disabled); a caller who is not a group admin gets a plain-text 403"
// @Failure 404 {object} jsonapi.Errors "Group not found"
// @Router /groups/{groupID}/ai-vision [get]
func (api *groupsAPI) getGroupAIVision(w http.ResponseWriter, r *http.Request) {
	group, user, ok := api.aiVisionGroup(w, r)
	if !ok {
		return
	}
	view, err := api.aiVision.GroupGet(r.Context(), user.TenantID, group.ID)
	if err != nil {
		api.renderGroupAIVisionError(w, r, err)
		return
	}
	_ = render.Render(w, r, &GroupAIVisionResponse{Data: *view})
}

// putGroupAIVision replaces the group's own AI scan settings.
//
// @Summary Set a group's AI scan providers
// @Description Replaces the group's own AI photo scan mode and providers, which replace the organization's setting for scans in this group.
// @Description mode inherit uses the organization's setting, custom uses these providers in order (at least one) and moves on to the next when one fails, and off turns AI scanning off in the group. The list is kept in every mode.
// @Description An entry without api_key keeps the stored key of the entry with the same id, kind and endpoint. Keys are stored encrypted and never returned.
// @Description An endpoint must be an https URL that is not a private, loopback or link-local address, unless the server allows private endpoints.
// @Description Refused with 403 group.ai_providers_not_allowed while the organization does not let groups set their own providers. Requires group admin role.
// @Tags groups
// @Accept json
// @Produce json
// @Param groupID path string true "Group ID"
// @Param data body GroupAIVisionRequest true "Mode and providers in order"
// @Success 200 {object} GroupAIVisionResponse "OK"
// @Failure 400 {object} jsonapi.Errors "Bad Request - invalid body"
// @Failure 403 {object} jsonapi.Errors "Forbidden - groups may not set their own providers (group.ai_providers_not_allowed); a caller who is not a group admin gets a plain-text 403"
// @Failure 404 {object} jsonapi.Errors "Group not found"
// @Failure 409 {object} jsonapi.Errors "Conflict - the settings were saved since the given revision (admin.tenant.ai_vision_conflict)"
// @Failure 422 {object} jsonapi.Errors "Unprocessable Entity - an invalid provider entry (admin.tenant.ai_provider_invalid)"
// @Router /groups/{groupID}/ai-vision [put]
func (api *groupsAPI) putGroupAIVision(w http.ResponseWriter, r *http.Request) {
	group, user, ok := api.aiVisionGroup(w, r)
	if !ok {
		return
	}
	var req GroupAIVisionRequest
	if !decodeAdminBody(w, r, &req) {
		return
	}
	in := make([]services.TenantAIProviderInput, 0, len(req.Providers))
	summary := make([]map[string]any, 0, len(req.Providers))
	for _, p := range req.Providers {
		in = append(in, providerInput(p))
		summary = append(summary, map[string]any{
			"kind":        p.Kind,
			"model":       p.Model,
			"base_url":    redactURL(p.BaseURL),
			"effort":      p.Effort,
			"key_changed": strings.TrimSpace(p.APIKey) != "",
		})
	}
	ctx, cancel := detachedContext(r, adminTenantStatusTimeout)
	defer cancel()
	view, err := api.aiVision.GroupPut(ctx, user.TenantID, group.ID, req.Revision, req.Mode, in)
	api.auditGroupAIVision(r, AuditActionGroupAIVisionUpdate, group.ID, err, map[string]any{"mode": req.Mode, "revision": req.Revision, "providers": summary})
	if err != nil {
		api.renderGroupAIVisionError(w, r, err)
		return
	}
	_ = render.Render(w, r, &GroupAIVisionResponse{Data: *view})
}

// testGroupAIVision sends a small scan through one provider of the group.
//
// @Summary Test an AI scan provider of a group
// @Description Sends a small image through the given provider, as the form holds it, and reports whether the provider answered.
// @Description An entry without api_key uses the stored key of the entry with the same id, kind and endpoint. The test spends a few vendor tokens. Requires group admin role.
// @Tags groups
// @Accept json
// @Produce json
// @Param groupID path string true "Group ID"
// @Param data body AdminTenantAIVisionTestRequest true "Provider"
// @Success 200 {object} AdminTenantAIVisionTestResponse "OK"
// @Failure 400 {object} jsonapi.Errors "Bad Request - invalid body"
// @Failure 403 {object} jsonapi.Errors "Forbidden - groups may not set their own providers (group.ai_providers_not_allowed); a caller who is not a group admin gets a plain-text 403"
// @Failure 404 {object} jsonapi.Errors "Group not found"
// @Router /groups/{groupID}/ai-vision/test [post]
func (api *groupsAPI) testGroupAIVision(w http.ResponseWriter, r *http.Request) {
	group, user, ok := api.aiVisionGroup(w, r)
	if !ok {
		return
	}
	var req AdminTenantAIVisionTestRequest
	if !decodeAdminBody(w, r, &req) {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), adminAIVisionTestTimeout)
	defer cancel()
	err := api.aiVision.GroupTest(ctx, user.TenantID, group.ID, providerInput(req.Provider))
	if errors.Is(err, services.ErrAIVisionGroupsNotAllowed) {
		api.renderGroupAIVisionError(w, r, err)
		return
	}
	result := AdminTenantAIVisionTestResult{OK: err == nil, Error: aiVisionTestErrorCode(err)}
	api.auditGroupAIVision(r, AuditActionGroupAIVisionTest, group.ID, err, map[string]any{"kind": req.Provider.Kind, "model": req.Provider.Model, "result": result.Error})
	_ = render.Render(w, r, &AdminTenantAIVisionTestResponse{Data: result})
}

// listGroupAIModels asks one provider of the group which models its key may
// use.
//
// @Summary List the models of an AI scan provider of a group
// @Description Asks the provider, as the form holds it, for the models its key may use. An entry without api_key uses the stored key of the entry with the same id, for the same kind and endpoint only. Requires group admin role.
// @Tags groups
// @Accept json
// @Produce json
// @Param groupID path string true "Group ID"
// @Param data body AdminTenantAIVisionTestRequest true "Provider"
// @Success 200 {object} AdminTenantAIVisionModelsResponse "OK"
// @Failure 400 {object} jsonapi.Errors "Bad Request - invalid body"
// @Failure 403 {object} jsonapi.Errors "Forbidden - groups may not set their own providers (group.ai_providers_not_allowed); a caller who is not a group admin gets a plain-text 403"
// @Failure 404 {object} jsonapi.Errors "Group not found"
// @Router /groups/{groupID}/ai-vision/models [post]
func (api *groupsAPI) listGroupAIModels(w http.ResponseWriter, r *http.Request) {
	group, user, ok := api.aiVisionGroup(w, r)
	if !ok {
		return
	}
	var req AdminTenantAIVisionTestRequest
	if !decodeAdminBody(w, r, &req) {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), adminAIVisionTestTimeout)
	defer cancel()
	models, err := api.aiVision.GroupModels(ctx, user.TenantID, group.ID, providerInput(req.Provider))
	if errors.Is(err, services.ErrAIVisionGroupsNotAllowed) {
		api.renderGroupAIVisionError(w, r, err)
		return
	}
	if models == nil {
		models = []aivision.ModelInfo{}
	}
	result := AdminTenantAIVisionModelsResult{Models: models, Error: aiVisionTestErrorCode(err)}
	api.auditGroupAIVision(r, AuditActionGroupAIVisionModels, group.ID, err, map[string]any{"kind": req.Provider.Kind, "base_url": redactURL(req.Provider.BaseURL), "result": result.Error})
	_ = render.Render(w, r, &AdminTenantAIVisionModelsResponse{Data: result})
}

// aiVisionGroup returns the group and caller of an AI settings route, or
// answers 403 when the server has no tenant and group providers.
func (api *groupsAPI) aiVisionGroup(w http.ResponseWriter, r *http.Request) (*groupRef, *userRef, bool) {
	group := groupFromContext(r.Context())
	user := appctx.UserFromContext(r.Context())
	if group == nil || user == nil {
		unprocessableEntityError(w, r, nil)
		return nil, nil, false
	}
	if api.aiVision == nil {
		_ = codedForbiddenError(w, r, ErrTenantAIProvidersDisabled, "admin.tenant.ai_providers_disabled")
		return nil, nil, false
	}
	return &groupRef{ID: group.ID}, &userRef{ID: user.ID, TenantID: user.TenantID}, true
}

func (api *groupsAPI) renderGroupAIVisionError(w http.ResponseWriter, r *http.Request, err error) {
	switch {
	case errors.Is(err, services.ErrAIVisionGroupsNotAllowed):
		_ = codedForbiddenError(w, r, err, GroupAIVisionNotAllowedCode)
	case errors.Is(err, services.ErrAIVisionConflict):
		_ = render.Render(w, r, jsonapi.NewErrors(jsonapi.Error{
			Err:            err,
			HTTPStatusCode: http.StatusConflict,
			StatusText:     "Conflict",
			Code:           AdminTenantAIVisionConflictCode,
		}))
	case errors.Is(err, services.ErrAIVisionInvalidProvider), errors.Is(err, services.ErrAIVisionKeyUnavailable):
		_ = render.Render(w, r, jsonapi.NewErrors(aiProviderInvalidError(err)))
	default:
		_ = renderEntityError(w, r, err)
	}
}

func (api *groupsAPI) auditGroupAIVision(r *http.Request, action, groupID string, err error, extra map[string]any) {
	if api.auditService == nil {
		return
	}
	user := appctx.UserFromContext(r.Context())
	if user == nil {
		return
	}
	var errMsg *string
	if err != nil {
		msg := err.Error()
		errMsg = &msg
	}
	tenantID := user.TenantID
	entityType := "location_group"
	// The change may have committed after the client went away; the audit
	// row is written all the same.
	ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), 10*time.Second)
	defer cancel()
	api.auditService.LogAuth(ctx, services.AuthEvent{
		Action:     action,
		UserID:     &user.ID,
		TenantID:   &tenantID,
		Success:    err == nil,
		Request:    r,
		ErrMsg:     errMsg,
		EntityType: &entityType,
		EntityID:   &groupID,
		Extra:      extra,
	})
}

// groupRef and userRef are the parts of a group and a user the AI settings
// handlers need.
type groupRef struct{ ID string }

type userRef struct{ ID, TenantID string }
