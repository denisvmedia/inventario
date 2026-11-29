package memory

import (
	"context"
	"fmt"
	"log/slog"
	"maps"
	"slices"
	"sync"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/google/uuid"
	"github.com/wk8/go-ordered-map/v2"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

type Registry[T any, P registry.PIDable[T]] struct {
	items   *orderedmap.OrderedMap[string, P]
	lock    *sync.RWMutex
	userID  string // For user-aware filtering (non-group models)
	groupID string // For group-aware filtering (group-scoped data models)
}

//go:noinline
func NewRegistry[T any, P registry.PIDable[T]]() *Registry[T, P] {
	return &Registry[T, P]{
		items: orderedmap.New[string, P](),
		lock:  &sync.RWMutex{},
	}
}

// Create stores item under a new id. A row with timestamps gets them from
// StampCreated, as the postgres store does on insert (see
// models.CreateStamper). It returns a copy of the stored row.
func (r *Registry[T, P]) Create(ctx context.Context, item T) (P, error) {
	// If userID is set, use CreateWithUser to ensure user context is applied
	if r.userID != "" {
		return r.CreateWithUser(ctx, item)
	}

	iitem := P(&item)
	// Always generate a new server-side ID for security (ignore any caller-provided ID).
	iitem.SetID(uuid.New().String())
	// Preserve an existing immutable UUID; generate one only when absent.
	if uuidable, ok := any(iitem).(models.UUIDable); ok {
		if uuidable.GetUUID() == "" {
			uuidable.SetUUID(uuid.New().String())
		}
	}
	stampCreated(iitem, time.Now())

	r.lock.Lock()
	r.items.Set(iitem.GetID(), iitem)
	r.lock.Unlock()

	return copyOut(&item), nil
}

// copyOut returns a copy of a stored item for a caller, so a change the
// caller makes does not reach the store. A struct copy shares the store's
// slices, maps and pointed-to values, so copyOut also copies those fields
// for the models callers change most: commodities, files, tenants, users,
// MFA secrets and groups. A model not listed here gets a struct copy only.
func copyOut[T any](item *T) *T {
	cp := *item
	switch c := any(&cp).(type) {
	case *models.Commodity:
		copyCommodityFields(c)
	case *models.FileEntity:
		c.File = clonePtr(c.File)
		c.Tags = slices.Clone(c.Tags)
		c.Links = slices.Clone(c.Links)
	case *models.Tenant:
		c.Domain = clonePtr(c.Domain)
		c.Settings = maps.Clone(c.Settings)
	case *models.User:
		c.LastLoginAt = clonePtr(c.LastLoginAt)
		c.DefaultGroupID = clonePtr(c.DefaultGroupID)
		c.AvatarPath = clonePtr(c.AvatarPath)
	case *models.UserMFASecret:
		c.BackupCodesHashed = slices.Clone(c.BackupCodesHashed)
		c.EnabledAt = clonePtr(c.EnabledAt)
		c.LastUsedAt = clonePtr(c.LastUsedAt)
	case *models.BackofficeUserMFASecret:
		c.BackupCodesHashed = slices.Clone(c.BackupCodesHashed)
		c.EnabledAt = clonePtr(c.EnabledAt)
		c.LastUsedAt = clonePtr(c.LastUsedAt)
	case *models.LocationGroup:
		c.HiddenSections = slices.Clone(c.HiddenSections)
		c.CurrencyMigrationID = clonePtr(c.CurrencyMigrationID)
		c.CurrentUserRole = clonePtr(c.CurrentUserRole)
	}
	return &cp
}

// copyCommodityFields gives c its own copy of every slice, map and
// pointed-to value it shares with the stored commodity it was copied from.
func copyCommodityFields(c *models.Commodity) {
	c.AreaID = clonePtr(c.AreaID)
	c.SellerID = clonePtr(c.SellerID)
	c.CoverFileID = clonePtr(c.CoverFileID)
	c.DeletedBy = clonePtr(c.DeletedBy)
	c.DeletedFromAreaID = clonePtr(c.DeletedFromAreaID)
	c.DeletedAt = clonePtr(c.DeletedAt)
	c.OriginalPrice = clonePtr(c.OriginalPrice)
	c.ConvertedOriginalPrice = clonePtr(c.ConvertedOriginalPrice)
	c.CurrentPrice = clonePtr(c.CurrentPrice)
	c.AcquisitionPrice = clonePtr(c.AcquisitionPrice)
	c.AcquisitionCurrency = clonePtr(c.AcquisitionCurrency)
	c.SalePrice = clonePtr(c.SalePrice)
	c.PurchaseDate = clonePtr(c.PurchaseDate)
	c.RegisteredDate = clonePtr(c.RegisteredDate)
	c.LastModifiedDate = clonePtr(c.LastModifiedDate)
	c.WarrantyExpiresAt = clonePtr(c.WarrantyExpiresAt)
	c.StatusDate = clonePtr(c.StatusDate)
	c.AssetNumber = clonePtr(c.AssetNumber)
	c.ExtraSerialNumbers = slices.Clone(c.ExtraSerialNumbers)
	c.PartNumbers = slices.Clone(c.PartNumbers)
	c.Tags = slices.Clone(c.Tags)
	c.URLs = slices.Clone(c.URLs)
	for i, u := range c.URLs {
		c.URLs[i] = clonePtr(u)
	}
	c.CustomFields = c.CustomFields.Clone()
}

// clonePtr returns a pointer to a copy of *p, or nil when p is nil.
func clonePtr[T any](p *T) *T {
	if p == nil {
		return nil
	}
	return new(*p)
}

func (r *Registry[_, P]) Get(ctx context.Context, id string) (P, error) {
	var zero P
	// Debug, not Info: this fires on every read, and the access log already
	// records the request that caused it. The type and user id are here for
	// tracing a visibility decision, which is a debugging question.
	slog.DebugContext(ctx, "Getting item", "entity_id", id, "user_id", r.userID, "entity_type", fmt.Sprintf("%T", zero))

	// The item is read and copied under the lock: a writer may change a
	// stored item in place while it holds the write lock.
	r.lock.RLock()
	defer r.lock.RUnlock()
	item, ok := r.items.Get(id)
	if !ok {
		return nil, registry.ErrNotFound
	}

	if !r.isItemVisible(item) || isTrashed(item) {
		return nil, registry.ErrNotFound
	}

	return copyOut(item), nil
}

func (r *Registry[_, P]) List(_ context.Context) ([]P, error) {
	r.lock.RLock()
	defer r.lock.RUnlock()

	items := make([]P, 0, r.items.Len())
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		item := pair.Value

		if !r.isItemVisible(item) || isTrashed(item) {
			continue
		}

		items = append(items, copyOut(item))
	}
	return items, nil
}

// Update replaces the stored row with the same id. It keeps the stored UUID,
// group and creator, maintains the timestamps as the postgres store does (see
// models.UpdateStamper), and returns a copy of the stored row.
func (r *Registry[T, P]) Update(ctx context.Context, item T) (P, error) {
	iitem := P(&item)

	r.lock.Lock()
	defer r.lock.Unlock()

	existingItem, ok := r.items.Get(iitem.GetID())
	if !ok {
		return nil, registry.ErrNotFound
	}

	if !r.isItemVisible(existingItem) || isTrashed(existingItem) {
		return nil, registry.ErrNotFound
	}
	if err := nextRevision(ctx, iitem, existingItem); err != nil {
		return nil, err
	}

	// Always overwrite the incoming UUID with the value from the existing record.
	// UUID is immutable after creation; callers must not be able to change it,
	// whether they supply a non-empty value or an empty one.
	if uuidable, ok := any(iitem).(models.UUIDable); ok {
		if existingUUIDable, ok := any(existingItem).(models.UUIDable); ok {
			uuidable.SetUUID(existingUUIDable.GetUUID())
		}
	}

	// Preserve group context from existing entity — GroupID and CreatedByUserID are
	// set by the registry on Create and must not be overwritten by callers.
	if groupAware, ok := any(iitem).(models.GroupAware); ok {
		if existingGroupAware, ok := any(existingItem).(models.GroupAware); ok {
			groupAware.SetGroupID(existingGroupAware.GetGroupID())
		}
	}
	if createdByAware, ok := any(iitem).(models.CreatedByUserAware); ok {
		if existingCreatedBy, ok := any(existingItem).(models.CreatedByUserAware); ok {
			createdByAware.SetCreatedByUserID(existingCreatedBy.GetCreatedByUserID())
		}
	}
	stampUpdated(iitem, existingItem, time.Now())

	r.items.Set(iitem.GetID(), iitem)
	return copyOut(&item), nil
}

func (r *Registry[_, P]) Delete(_ context.Context, id string) error {
	r.lock.Lock()
	defer r.lock.Unlock()

	if r.userID != "" || r.groupID != "" {
		existingItem, ok := r.items.Get(id)
		if !ok {
			return registry.ErrNotFound
		}

		if !r.isItemVisible(existingItem) {
			return registry.ErrNotFound
		}
	}

	// For non-user-aware registries, just delete (no error if item doesn't exist)
	r.items.Delete(id)
	return nil
}

func (r *Registry[_, P]) Count(_ context.Context) (int, error) {
	r.lock.RLock()
	defer r.lock.RUnlock()

	count := 0
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		if r.isItemVisible(pair.Value) && !isTrashed(pair.Value) {
			count++
		}
	}
	return count, nil
}

// trashable is implemented by the models that go to Trash instead of being
// deleted (models.Commodity, models.FileEntity).
type trashable interface {
	IsTrashed() bool
}

// revisioned is implemented by the models whose Revision counts their
// writes (models.Commodity). The base Update stores the next revision and,
// when the context names one (registry.WithExpectedRevision), refuses a
// write based on another with registry.ErrRevisionConflict.
type revisioned interface {
	GetRevision() int64
	SetRevision(revision int64)
}

// nextRevision checks item against the revision ctx expects of existing and
// gives it existing's next revision. The caller holds the write lock.
func nextRevision[P any](ctx context.Context, item, existing P) error {
	next, ok := any(item).(revisioned)
	if !ok {
		return nil
	}
	stored, ok := any(existing).(revisioned)
	if !ok {
		return nil
	}
	if expected, ok := registry.ExpectedRevisionFromContext(ctx); ok && expected != stored.GetRevision() {
		return errxtrace.Classify(registry.ErrRevisionConflict, errx.Attrs("expected_revision", expected, "revision", stored.GetRevision()))
	}
	next.SetRevision(stored.GetRevision() + 1)
	return nil
}

// isTrashed reports whether item is in Trash. The ordinary reads of the base
// registry (Get, List, Count, Update and their *WithUser forms) skip trashed
// items, matching the deleted_at IS NULL filter of the postgres registries;
// the trash methods of the commodity and file registries read the map
// directly.
func isTrashed[P any](item P) bool {
	t, ok := any(item).(trashable)
	return ok && t.IsTrashed()
}

// isItemVisible checks if an item should be visible to the current registry context.
// For group-scoped entities (GroupAware), it filters by groupID.
// For user-scoped entities (UserAware), it filters by userID.
// For data models accessed without group context, it falls back to createdByUserID.
func (r *Registry[_, P]) isItemVisible(item P) bool {
	// Group-aware filtering takes priority for data models
	if r.groupID != "" {
		if groupAware, ok := any(item).(models.GroupAware); ok {
			return groupAware.GetGroupID() == r.groupID
		}
	}

	// User-aware filtering for non-group models (refresh tokens, settings, etc.)
	if r.userID != "" {
		if userAware, ok := any(item).(models.UserAware); ok {
			return userAware.GetUserID() == r.userID
		}
		// Fallback for group-scoped data models accessed without group context:
		// filter by CreatedByUserID (preserves old user-based isolation behavior during transition)
		if createdByAware, ok := any(item).(models.CreatedByUserAware); ok {
			return createdByAware.GetCreatedByUserID() == r.userID
		}
	}

	// If no filtering context is set, or entity doesn't implement filtering interfaces, it's visible
	return true
}

// User-aware methods that filter by user_id

// SetUserContext is a no-op for Memory as it doesn't use database-level RLS
func (r *Registry[T, P]) SetUserContext(ctx context.Context, userID string) error {
	// Memory doesn't support database-level RLS, so this is a no-op
	// User filtering is done at the application level
	return nil
}

// WithUserContext executes a function with user context (no-op for Memory)
func (r *Registry[T, P]) WithUserContext(ctx context.Context, userID string, fn func(context.Context) error) error {
	// Memory doesn't support database-level RLS, so just execute the function
	return fn(ctx)
}

// CreateWithUser creates an entity with user context. Like Create it stamps
// the timestamps and returns a copy of the stored row.
func (r *Registry[T, P]) CreateWithUser(ctx context.Context, item T) (P, error) {
	// Use registry's userID if available, otherwise extract from context
	userID := r.userID
	if userID == "" {
		userID = registry.UserIDFromContext(ctx)
		if userID == "" {
			return nil, errxtrace.Classify(registry.ErrUserContextRequired)
		}
	}

	iitem := P(&item)

	// Set user_id on the entity if it's UserAware (non-group models)
	if userAware, ok := any(iitem).(models.UserAware); ok {
		userAware.SetUserID(userID)
	}

	// Set created_by_user_id on the entity if it's CreatedByUserAware (group-scoped models)
	if createdByAware, ok := any(iitem).(models.CreatedByUserAware); ok {
		createdByAware.SetCreatedByUserID(userID)
	}

	// Set group_id on the entity if it's GroupAware and we have a groupID
	if r.groupID != "" {
		if groupAware, ok := any(iitem).(models.GroupAware); ok {
			groupAware.SetGroupID(r.groupID)
		}
	}

	// Set tenant_id on the entity if it's TenantAware — get from user in context.
	// The registry itself does not store tenantID, so we derive it from the user context.
	if tenantAware, ok := any(iitem).(models.TenantAware); ok {
		if user := appctx.UserFromContext(ctx); user != nil && user.TenantID != "" {
			tenantAware.SetTenantID(user.TenantID)
		}
	}

	// Always generate a new server-side ID for security (ignore any caller-provided ID).
	iitem.SetID(uuid.New().String())
	// Preserve an existing immutable UUID; generate one only when absent.
	if uuidable, ok := any(iitem).(models.UUIDable); ok {
		if uuidable.GetUUID() == "" {
			uuidable.SetUUID(uuid.New().String())
		}
	}
	stampCreated(iitem, time.Now())

	r.lock.Lock()
	r.items.Set(iitem.GetID(), iitem)
	r.lock.Unlock()

	return copyOut(&item), nil
}

// GetWithUser gets an entity with user context and validates ownership
func (r *Registry[_, P]) GetWithUser(ctx context.Context, id string) (P, error) {
	// Use registry's userID if available, otherwise extract from context
	userID := r.userID
	if userID == "" {
		userID = registry.UserIDFromContext(ctx)
		if userID == "" {
			return nil, errxtrace.Classify(registry.ErrUserContextRequired)
		}
	}

	r.lock.RLock()
	item, ok := r.items.Get(id)
	r.lock.RUnlock()
	if !ok || isTrashed(item) {
		return nil, registry.ErrNotFound
	}

	// Check if the entity belongs to the user
	if userAware, ok := any(item).(models.UserAware); ok {
		if userAware.GetUserID() != userID {
			return nil, registry.ErrNotFound
		}
	}

	return copyOut(item), nil
}

// ListWithUser lists entities with user context filtering
func (r *Registry[_, P]) ListWithUser(ctx context.Context) ([]P, error) {
	// Use registry's userID if available, otherwise extract from context
	userID := r.userID
	if userID == "" {
		userID = registry.UserIDFromContext(ctx)
		if userID == "" {
			return nil, errxtrace.Classify(registry.ErrUserContextRequired)
		}
	}

	var filteredItems []P
	r.lock.RLock()
	// Iterate from the oldest to the newest
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		item := pair.Value
		if isTrashed(item) {
			continue
		}

		// Check if the entity belongs to the user
		if userAware, ok := any(item).(models.UserAware); ok {
			if userAware.GetUserID() == userID {
				filteredItems = append(filteredItems, copyOut(item))
			}
		} else {
			// If entity is not UserAware, include it (for backward compatibility)
			filteredItems = append(filteredItems, copyOut(item))
		}
	}
	r.lock.RUnlock()

	return filteredItems, nil
}

// UpdateWithUser updates an entity with user context. Like Update it
// maintains the timestamps and returns a copy of the stored row.
func (r *Registry[T, P]) UpdateWithUser(ctx context.Context, item T) (P, error) {
	// Use registry's userID if available, otherwise extract from context
	userID := r.userID
	if userID == "" {
		userID = registry.UserIDFromContext(ctx)
		if userID == "" {
			return nil, errxtrace.Classify(registry.ErrUserContextRequired)
		}
	}

	iitem := P(&item)

	// Set user_id on the entity if it's UserAware
	if userAware, ok := any(iitem).(models.UserAware); ok {
		userAware.SetUserID(userID)
	}

	// Validate ownership before update
	_, err := r.GetWithUser(ctx, iitem.GetID())
	if err != nil {
		return nil, err
	}

	r.lock.Lock()
	defer r.lock.Unlock()

	existingItem, ok := r.items.Get(iitem.GetID())
	if !ok || isTrashed(existingItem) {
		return nil, registry.ErrNotFound
	}
	if err := nextRevision(ctx, iitem, existingItem); err != nil {
		return nil, err
	}

	// Preserve immutable UUID from existing entity
	if uuidable, ok := any(iitem).(models.UUIDable); ok {
		if existingUUIDable, ok := any(existingItem).(models.UUIDable); ok {
			uuidable.SetUUID(existingUUIDable.GetUUID())
		}
	}

	// Preserve group context from existing entity
	if groupAware, ok := any(iitem).(models.GroupAware); ok {
		if existingGroupAware, ok := any(existingItem).(models.GroupAware); ok {
			groupAware.SetGroupID(existingGroupAware.GetGroupID())
		}
	}
	if createdByAware, ok := any(iitem).(models.CreatedByUserAware); ok {
		if existingCreatedBy, ok := any(existingItem).(models.CreatedByUserAware); ok {
			createdByAware.SetCreatedByUserID(existingCreatedBy.GetCreatedByUserID())
		}
	}
	stampUpdated(iitem, existingItem, time.Now())

	r.items.Set(iitem.GetID(), iitem)
	return copyOut(&item), nil
}

// DeleteWithUser deletes an entity with user context
func (r *Registry[_, _]) DeleteWithUser(ctx context.Context, id string) error {
	// Use registry's userID if available, otherwise extract from context
	userID := r.userID
	if userID == "" {
		userID = registry.UserIDFromContext(ctx)
		if userID == "" {
			return errxtrace.Classify(registry.ErrUserContextRequired)
		}
	}

	// Validate ownership before delete
	_, err := r.GetWithUser(ctx, id)
	if err != nil {
		return err
	}

	r.lock.Lock()
	r.items.Delete(id)
	r.lock.Unlock()
	return nil
}

// CountWithUser counts entities with user context filtering
func (r *Registry[_, _]) CountWithUser(ctx context.Context) (int, error) {
	// Use registry's userID if available, otherwise extract from context
	userID := r.userID
	if userID == "" {
		userID = registry.UserIDFromContext(ctx)
		if userID == "" {
			return 0, errxtrace.Classify(registry.ErrUserContextRequired)
		}
	}

	// Get filtered list and return count
	filteredItems, err := r.ListWithUser(ctx)
	if err != nil {
		return 0, err
	}

	return len(filteredItems), nil
}
