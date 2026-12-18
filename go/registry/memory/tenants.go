package memory

import (
	"context"
	"encoding/json"
	"errors"
	"maps"
	"sort"
	"strings"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

var _ registry.TenantRegistry = (*TenantRegistry)(nil)

type baseTenantRegistry = Registry[models.Tenant, *models.Tenant]

type TenantRegistry struct {
	*baseTenantRegistry
	// userRegistry / groupRegistry, when set, let ListAdmin compute the
	// user_count and group_count columns the admin listing surfaces.
	// Tests that construct the registry directly (without going through
	// NewFactorySet) can leave these nil — counts then degrade to zero,
	// which is the same shape the FE renders when those tables happen to
	// be empty for a tenant.
	userRegistry  registry.UserRegistry
	groupRegistry registry.LocationGroupRegistry
}

func NewTenantRegistry() *TenantRegistry {
	return &TenantRegistry{
		baseTenantRegistry: NewRegistry[models.Tenant, *models.Tenant](),
	}
}

// SetCountRegistries wires the user + location-group registries the
// memory ListAdmin uses to compute its cross-table counts. NewFactorySet
// calls this once all three registries exist; targeted tests that don't
// touch ListAdmin can skip the wiring.
func (r *TenantRegistry) SetCountRegistries(u registry.UserRegistry, g registry.LocationGroupRegistry) {
	r.userRegistry = u
	r.groupRegistry = g
}

// Create wraps the base Create to default the registration mode to closed
// and the plan_id to "unlimited", mirroring the DB-level defaults on the
// tenants table. The base Create stamps the timestamps and returns a copy.
func (r *TenantRegistry) Create(ctx context.Context, tenant models.Tenant) (*models.Tenant, error) {
	if tenant.RegistrationMode == "" {
		tenant.RegistrationMode = models.RegistrationModeClosed
	}
	if tenant.PlanID == "" {
		tenant.PlanID = models.PlanUnlimited.ID
	}
	if err := r.checkSlugFree(ctx, tenant); err != nil {
		return nil, err
	}
	if err := r.checkDomainFree(ctx, tenant); err != nil {
		return nil, err
	}
	return r.baseTenantRegistry.Create(ctx, tenant)
}

// Update wraps the base Update to keep the registration mode + plan id
// consistent with the schema: empty zero-values are normalised to the
// DB defaults (closed / unlimited) before persisting. The base Update keeps
// the stored created_at, sets updated_at to now and returns a copy.
func (r *TenantRegistry) Update(ctx context.Context, tenant models.Tenant) (*models.Tenant, error) {
	if tenant.RegistrationMode == "" {
		tenant.RegistrationMode = models.RegistrationModeClosed
	}
	if tenant.PlanID == "" {
		tenant.PlanID = models.PlanUnlimited.ID
	}
	if _, err := r.baseTenantRegistry.Get(ctx, tenant.ID); err != nil {
		return nil, err
	}
	if err := r.checkSlugFree(ctx, tenant); err != nil {
		return nil, err
	}
	if err := r.checkDomainFree(ctx, tenant); err != nil {
		return nil, err
	}
	return r.baseTenantRegistry.Update(ctx, tenant)
}

// UpdateFields copies the named fields onto the stored row under the
// registry's lock, so the row's other fields keep what it holds, and returns
// the row as stored.
func (r *TenantRegistry) UpdateFields(_ context.Context, tenant models.Tenant, fields ...registry.TenantField) (*models.Tenant, error) {
	if err := registry.CheckTenantFieldsUpdate(tenant, fields); err != nil {
		return nil, err
	}

	r.lock.Lock()
	defer r.lock.Unlock()

	existing, ok := r.items.Get(tenant.ID)
	if !ok {
		return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "Tenant", "entity_id", tenant.ID))
	}
	updated := *existing
	registry.ApplyTenantFields(&updated, tenant, fields)
	if err := r.checkUniqueLocked(updated, existing); err != nil {
		return nil, err
	}
	stampUpdated(&updated, existing, time.Now())
	r.items.Set(updated.ID, copyOut(&updated))
	return copyOut(&updated), nil
}

// checkUniqueLocked refuses a slug or a domain that updated takes and another
// tenant already has, as the unique indexes do in postgres. Only a value the
// write changes is checked. The caller holds the write lock.
func (r *TenantRegistry) checkUniqueLocked(updated models.Tenant, existing *models.Tenant) error {
	newSlug := updated.Slug != existing.Slug
	newDomain := updated.Domain != nil && !sameDomainPtr(updated.Domain, existing.Domain)
	if !newSlug && !newDomain {
		return nil
	}
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		other := pair.Value
		if other.ID == updated.ID {
			continue
		}
		if newSlug && other.Slug == updated.Slug {
			return errxtrace.Classify(registry.ErrSlugAlreadyExists, errx.Attrs("slug", updated.Slug))
		}
		if newDomain && other.Domain != nil && *other.Domain == *updated.Domain {
			return errxtrace.Classify(registry.ErrDomainAlreadyExists, errx.Attrs("domain", *updated.Domain))
		}
	}
	return nil
}

func sameDomainPtr(a, b *string) bool {
	if a == nil || b == nil {
		return a == b
	}
	return *a == *b
}

// SetSettingsKey writes one key of the tenant's settings, or removes it, under
// the registry's lock, so the row's other fields and keys keep what it holds.
func (r *TenantRegistry) SetSettingsKey(_ context.Context, tenantID, key string, value json.RawMessage, expectedRevision *int) error {
	var decoded any
	if value != nil {
		if err := json.Unmarshal(value, &decoded); err != nil {
			return err
		}
	}

	r.lock.Lock()
	defer r.lock.Unlock()

	existing, ok := r.items.Get(tenantID)
	if !ok {
		return registry.ErrNotFound
	}
	if expectedRevision != nil && settingsRevision(existing.Settings[key]) != *expectedRevision {
		return registry.ErrSettingsConflict
	}
	updated := *existing
	updated.Settings = models.TenantSettings{}
	maps.Copy(updated.Settings, existing.Settings)
	if value == nil {
		delete(updated.Settings, key)
	} else {
		updated.Settings[key] = decoded
	}
	stampUpdated(&updated, existing, time.Now())
	r.items.Set(updated.ID, copyOut(&updated))
	return nil
}

// checkSlugFree refuses a slug another tenant already has, as the unique
// index on tenants.slug does in postgres. An empty slug is let through:
// the model validation that refuses it runs before a registry write, and
// test fixtures that skip it seed tenants with no slug at all.
func (r *TenantRegistry) checkSlugFree(ctx context.Context, tenant models.Tenant) error {
	if tenant.Slug == "" {
		return nil
	}
	other, err := r.GetBySlug(ctx, tenant.Slug)
	switch {
	case errors.Is(err, registry.ErrNotFound):
		return nil
	case err != nil:
		return err
	case other.ID != tenant.ID:
		return errxtrace.Classify(registry.ErrSlugAlreadyExists, errx.Attrs("slug", tenant.Slug))
	default:
		return nil
	}
}

// checkDomainFree refuses a domain another tenant already has, as the unique
// index on tenants.domain does in postgres. A tenant without a domain is let
// through, as the index lets NULL through.
func (r *TenantRegistry) checkDomainFree(ctx context.Context, tenant models.Tenant) error {
	if tenant.Domain == nil {
		return nil
	}
	tenants, err := r.List(ctx)
	if err != nil {
		return err
	}
	for _, other := range tenants {
		if other.ID != tenant.ID && other.Domain != nil && *other.Domain == *tenant.Domain {
			return errxtrace.Classify(registry.ErrDomainAlreadyExists, errx.Attrs("domain", *tenant.Domain))
		}
	}
	return nil
}

// GetDefault returns the tenant marked as default (IsDefault == true).
func (r *TenantRegistry) GetDefault(ctx context.Context) (*models.Tenant, error) {
	tenants, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	for _, tenant := range tenants {
		if tenant.IsDefault {
			return tenant, nil
		}
	}

	return nil, registry.ErrNotFound
}

// GetBySlug returns a tenant by its slug
func (r *TenantRegistry) GetBySlug(ctx context.Context, slug string) (*models.Tenant, error) {
	tenants, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	for _, tenant := range tenants {
		if tenant.Slug == slug {
			return tenant, nil
		}
	}

	return nil, registry.ErrNotFound
}

// ListAdmin returns the memory equivalent of postgres' admin tenant
// listing — filter, sort and paginate the in-memory rows, then attach
// user_count + group_count from the linked registries (or zero when the
// registries aren't wired). Mirrors the postgres implementation's
// "Total is post-filter, pre-pagination" semantics so callers see one
// invariant across backends.
func (r *TenantRegistry) ListAdmin(ctx context.Context, opts registry.AdminTenantListOptions) ([]*registry.AdminTenantListItem, int, error) {
	tenants, err := r.List(ctx)
	if err != nil {
		return nil, 0, err
	}

	filtered := filterTenantsByQuery(tenants, opts.Query)
	sortTenants(filtered, opts.SortField, opts.SortDesc)
	total := len(filtered)

	pageRows := paginate(filtered, opts.Page, opts.PerPage)
	if pageRows == nil {
		return nil, total, nil
	}

	items := make([]*registry.AdminTenantListItem, 0, len(pageRows))
	for _, t := range pageRows {
		userCount, err := r.countUsersForTenant(ctx, t.ID)
		if err != nil {
			return nil, 0, err
		}
		groupCount, err := r.countGroupsForTenant(ctx, t.ID)
		if err != nil {
			return nil, 0, err
		}
		tenant := *t // copy so callers don't share the registry's pointer
		items = append(items, &registry.AdminTenantListItem{
			Tenant:     &tenant,
			UserCount:  userCount,
			GroupCount: groupCount,
		})
	}
	return items, total, nil
}

// filterTenantsByQuery applies the case-insensitive ILIKE-style substring
// match on name/slug/domain. An empty query returns the input unchanged.
func filterTenantsByQuery(tenants []*models.Tenant, query string) []*models.Tenant {
	q := strings.ToLower(strings.TrimSpace(query))
	if q == "" {
		return tenants
	}
	filtered := tenants[:0:0]
	for _, t := range tenants {
		domain := ""
		if t.Domain != nil {
			domain = *t.Domain
		}
		haystack := strings.ToLower(t.Name + " " + t.Slug + " " + domain)
		if strings.Contains(haystack, q) {
			filtered = append(filtered, t)
		}
	}
	return filtered
}

// sortTenants sorts the slice in place by the requested column.
// Unknown sort fields fall back to name asc. The id tiebreaker is
// ALWAYS ascending regardless of `desc` so pagination is deterministic
// across asc/desc requests and consistent with postgres's
// `ORDER BY t.<col> <dir>, t.id ASC` (id is always ASC there too).
//
// The primary-key direction is implemented by operand-swap on
// tenantPrimaryLess — `!less` would violate strict-weak-ordering for
// equal keys (both directions would return true). Equal primary keys
// fall through to tenantIDLess, which is asc unconditionally.
//
//revive:disable-next-line:flag-parameter // SortDesc is the natural shape for the public AdminTenantListOptions; threading it down via the same field keeps the call site readable.
func sortTenants(tenants []*models.Tenant, field registry.AdminTenantSortField, desc bool) {
	if !field.IsValid() {
		field = registry.AdminTenantSortName
	}
	sort.SliceStable(tenants, func(i, j int) bool {
		a, b := tenants[i], tenants[j]
		// Apply direction only to the primary key.
		var primary int
		switch {
		case tenantPrimaryLess(a, b, field):
			primary = -1
		case tenantPrimaryLess(b, a, field):
			primary = 1
		}
		if desc {
			primary = -primary
		}
		if primary != 0 {
			return primary < 0
		}
		// Equal primary key → id tiebreaker, always ascending.
		return a.ID < b.ID
	})
}

// tenantPrimaryLess is a strict less-than on the chosen field only.
// Returns false when the field values are equal; the id tiebreaker is
// applied by sortTenants directly and stays ascending regardless of
// the sort direction.
func tenantPrimaryLess(a, b *models.Tenant, field registry.AdminTenantSortField) bool {
	switch field {
	case registry.AdminTenantSortSlug:
		return a.Slug < b.Slug
	case registry.AdminTenantSortCreatedAt:
		return a.CreatedAt.Before(b.CreatedAt)
	case registry.AdminTenantSortStatus:
		return string(a.Status) < string(b.Status)
	}
	return a.Name < b.Name
}

// countUsersForTenant returns the user count from the linked registry.
// Unwired (NewTenantRegistry without SetCountRegistries — targeted
// tests that don't touch ListAdmin) returns (0, nil) by design; once
// the linkage is present, registry errors are propagated rather than
// swallowed so a broken backend doesn't masquerade as an empty tenant.
func (r *TenantRegistry) countUsersForTenant(ctx context.Context, tenantID string) (int, error) {
	if r.userRegistry == nil {
		return 0, nil
	}
	users, err := r.userRegistry.ListByTenant(ctx, tenantID)
	if err != nil {
		return 0, err
	}
	return len(users), nil
}

// countGroupsForTenant mirrors countUsersForTenant for the location
// group registry.
func (r *TenantRegistry) countGroupsForTenant(ctx context.Context, tenantID string) (int, error) {
	if r.groupRegistry == nil {
		return 0, nil
	}
	groups, err := r.groupRegistry.ListByTenant(ctx, tenantID)
	if err != nil {
		return 0, err
	}
	return len(groups), nil
}

// paginate slices `rows` to the requested page. Returns nil when the
// requested page is past the end of the slice — callers should treat
// this as "no rows for this page" without erroring.
func paginate[T any](rows []T, page, perPage int) []T {
	if page <= 0 {
		page = 1
	}
	if perPage <= 0 {
		perPage = 50
	}
	offset := (page - 1) * perPage
	if offset >= len(rows) {
		return nil
	}
	end := min(offset+perPage, len(rows))
	return rows[offset:end]
}

// GetAdmin mirrors the postgres single-row detail lookup for the
// in-memory backend. Walks the in-memory user / group registries to
// derive the same counts.
func (r *TenantRegistry) GetAdmin(ctx context.Context, tenantID string) (*registry.AdminTenantListItem, error) {
	if tenantID == "" {
		return nil, registry.ErrFieldRequired
	}
	tenant, err := r.Get(ctx, tenantID)
	if err != nil {
		return nil, err
	}
	userCount, err := r.countUsersForTenant(ctx, tenantID)
	if err != nil {
		return nil, err
	}
	groupCount, err := r.countGroupsForTenant(ctx, tenantID)
	if err != nil {
		return nil, err
	}
	t := *tenant // copy so callers don't share the registry's pointer
	return &registry.AdminTenantListItem{
		Tenant:     &t,
		UserCount:  userCount,
		GroupCount: groupCount,
	}, nil
}

// GetByDomain returns a tenant by its domain
func (r *TenantRegistry) GetByDomain(ctx context.Context, domain string) (*models.Tenant, error) {
	tenants, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	for _, tenant := range tenants {
		if tenant.Domain == nil {
			continue
		}
		if *tenant.Domain == domain {
			return tenant, nil
		}
	}

	return nil, registry.ErrNotFound
}

// settingsRevision reads the "revision" of a settings value, 0 when it has
// none, as the postgres registry does.
func settingsRevision(v any) int {
	m, ok := v.(map[string]any)
	if !ok {
		return 0
	}
	switch n := m["revision"].(type) {
	case float64:
		return int(n)
	case int:
		return n
	}
	return 0
}
