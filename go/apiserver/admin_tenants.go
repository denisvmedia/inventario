package apiserver

import (
	"errors"
	"net/http"
	"sync"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/render"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/internal/aivision"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
	adminservice "go.5x5.cz/inventario/services/admin"
)

// adminTenantsAPI backs /admin/tenants. Holds the FactorySet directly
// (not the per-request user-aware Set) because the admin surface
// intentionally crosses tenants — using the user-aware registries would
// limit the admin to their own tenant, defeating the surface.
//
// The writes (#1037) go through the admin service the `inventario
// tenants` commands use, so the back office and the CLI apply one set of
// rules.
type adminTenantsAPI struct {
	factorySet   *registry.FactorySet
	auditService services.AuditLogger
	service      *adminservice.Service
	// baseDomain is the normalized tenant base domain, "" in single-tenant
	// mode.
	baseDomain string
	// deletions holds the IDs of the tenants this process is deleting, so a
	// repeated delete request does not start a second run.
	deletions sync.Map
	// aiVision stores the tenants' own AI scan providers (#3169); nil when
	// the operator does not let tenants set them. serverAIProvider is the
	// server-wide provider, nil when there is none.
	aiVision         *services.AIVisionSettingsService
	serverAIProvider aivision.Provider
}

// listTenants returns a paginated, filtered, sorted listing of every
// tenant in the deployment along with per-tenant computed user_count
// and group_count.
//
// The endpoint crosses tenants by design — see RequireSystemAdmin gate
// above — and the registry layer bypasses RLS via `SET LOCAL
// row_security = off` on the join tx so the count subqueries don't
// silently return zero when the connection role's BYPASSRLS attribute
// is revoked.
//
// @Summary List tenants (admin)
// @Description Returns every tenant with computed user_count and group_count. Pagination via ?page&per_page; ?q matches name/slug/domain (ILIKE); ?sort=<field> with optional `-` prefix for desc, or explicit ?order=asc|desc.
// @Tags admin
// @Produce json-api
// @Param page query int false "Page number (default 1)"
// @Param per_page query int false "Items per page (default 50, max 100)"
// @Param q query string false "Search term — ILIKE match on name/slug/domain"
// @Param sort query string false "Sort field: name|slug|created_at|status (prefix with - for desc)"
// @Param order query string false "Sort direction override: asc|desc (wins over `-` prefix)"
// @Success 200 {object} jsonapi.AdminTenantsResponse "OK"
// @Failure 401 {object} jsonapi.Errors "Unauthorized - back-office authentication required"
// @Failure 403 {object} jsonapi.Errors "Account disabled"
// @Router /admin/tenants [get]
func (api *adminTenantsAPI) listTenants(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	page, perPage := parsePagination(q.Get("page"), q.Get("per_page"))

	sortField, sortDesc := parseAdminSortAndOrder(q.Get("sort"), q.Get("order"))
	opts := registry.AdminTenantListOptions{
		Page:      page,
		PerPage:   perPage,
		Query:     q.Get("q"),
		SortField: registry.AdminTenantSortField(sortField),
		SortDesc:  sortDesc,
	}

	items, total, err := api.factorySet.TenantRegistry.ListAdmin(r.Context(), opts)
	if err != nil {
		api.auditList(r, "admin.list_tenants", err)
		_ = renderEntityError(w, r, err)
		return
	}

	setPaginationHeaders(w, page, perPage, total)
	// Audit AFTER render so a JSON-encoding / response-writer failure
	// turns into a Success=false row instead of silently claiming the
	// client got their data. The 500 still surfaces via
	// internalServerError; the audit row simply reflects the actual
	// final outcome.
	renderErr := render.Render(w, r, jsonapi.NewAdminTenantsResponse(items, page, perPage, total))
	api.auditList(r, "admin.list_tenants", renderErr)
	if renderErr != nil {
		_ = internalServerError(w, r, renderErr)
	}
}

// getTenant returns a single tenant detail row (same shape as a list
// item — the issue spec is explicit: "No nested users / groups").
//
// @Summary Get tenant (admin)
// @Description Returns the tenant row with computed user_count and group_count. No nested users or groups list — those live behind GET /admin/tenants/{tenantID}/users (#1746).
// @Tags admin
// @Produce json-api
// @Param tenantID path string true "Tenant ID"
// @Success 200 {object} jsonapi.AdminTenantResponse "OK"
// @Failure 401 {object} jsonapi.Errors "Unauthorized - back-office authentication required"
// @Failure 403 {object} jsonapi.Errors "Account disabled"
// @Failure 404 {object} jsonapi.Errors "Tenant not found"
// @Router /admin/tenants/{tenantID} [get]
func (api *adminTenantsAPI) getTenant(w http.ResponseWriter, r *http.Request) {
	tenantID := chi.URLParam(r, "tenantID")
	if tenantID == "" {
		api.auditGet(r, tenantID, registry.ErrNotFound)
		_ = renderEntityError(w, r, registry.ErrNotFound)
		return
	}

	// GetAdmin runs a single tx with row_security=off plus COUNT
	// subqueries for user_count + group_count — semantics identical to
	// the listing endpoint and O(1) regardless of tenant size. The
	// previous "ListByTenant + len()" implementation scaled linearly
	// with tenant data and skipped the fail-loud RLS guard.
	item, err := api.factorySet.TenantRegistry.GetAdmin(r.Context(), tenantID)
	if err != nil {
		api.auditGet(r, tenantID, err)
		_ = renderEntityError(w, r, err)
		return
	}

	// Audit AFTER render — see listTenants for the rationale.
	renderErr := render.Render(w, r, jsonapi.NewAdminTenantResponse(item))
	api.auditGet(r, tenantID, renderErr)
	if renderErr != nil {
		_ = internalServerError(w, r, renderErr)
	}
}

// auditList records an `admin.list_tenants` audit row regardless of
// success/failure. Cross-tenant calls have no single tenant subject so
// SubjectType/SubjectID stay nil — the admin user (ActorID) and the
// success/error pair are what compliance reviewers want from the
// listing audit.
func (api *adminTenantsAPI) auditList(r *http.Request, action string, opErr error) {
	if api.auditService == nil {
		return
	}
	ev := services.AdminEvent{
		Action:  action,
		ActorID: actorIDFromRequest(r),
		Success: opErr == nil,
		Request: r,
		ErrMsg:  strPtrFromErr(opErr),
	}
	api.auditService.LogAdmin(r.Context(), ev)
}

// auditGet records an `admin.get_tenant` audit row. Captures the
// target tenant ID so the audit trail tracks "who looked at what".
func (api *adminTenantsAPI) auditGet(r *http.Request, tenantID string, opErr error) {
	if api.auditService == nil {
		return
	}
	subject := nullableString(tenantID)
	ev := services.AdminEvent{
		Action:      "admin.get_tenant",
		ActorID:     actorIDFromRequest(r),
		TenantID:    subject,
		SubjectType: stringPtr("tenant"),
		SubjectID:   subject,
		Success:     opErr == nil && !errors.Is(opErr, registry.ErrNotFound),
		Request:     r,
		ErrMsg:      strPtrFromErr(opErr),
	}
	api.auditService.LogAdmin(r.Context(), ev)
}

// actorIDFromRequest pulls the back-office admin actor ID off the
// context for use as the AdminEvent.ActorID field. Returns nil when no
// admin actor is attached — RequireBackofficeAuth should have rejected
// the request before reaching the handler, so a missing actor here is
// a wiring bug, not a data-loss path. The legacy impersonation routes
// still run under the tenant gate; their handlers do not call this
// helper, they read the tenant user directly (see admin_impersonation.go).
//
// Mutating handlers in admin_groups.go and admin_group_members.go
// short-circuit on a nil actor with a 401 (mirroring blockUser/unblockUser
// in admin_users.go) before reaching this helper — read paths intentionally
// fall through to a NULL ActorID audit row so a wiring-bug deploy is at
// least observable in the audit trail.
func actorIDFromRequest(r *http.Request) *string {
	actor := appctx.AdminActorFromContext(r.Context())
	if actor == nil || actor.ID == "" {
		return nil
	}
	id := actor.ID
	return &id
}

// parseTriStateBool decodes a ?key=true / ?key=false / unset query
// param into the *bool tri-state filter the registry layer expects.
// Unknown values are treated as "unset" rather than 4xx — the FE may
// send legacy variants ("True", "1") during a multi-version rollout;
// the strict subset is documented in the swagger annotation so the FE
// codegen knows the canonical form.
func parseTriStateBool(raw string) *bool {
	switch raw {
	case "true":
		t := true
		return &t
	case "false":
		f := false
		return &f
	}
	return nil
}
