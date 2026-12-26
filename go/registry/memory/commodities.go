package memory

import (
	"context"
	"errors"
	"maps"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/go-extras/go-kit/must"
	"github.com/shopspring/decimal"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// CommodityRegistryFactory creates CommodityRegistry instances with proper context
type CommodityRegistryFactory struct {
	baseCommodityRegistry *Registry[models.Commodity, *models.Commodity]
	areaRegistry          *AreaRegistryFactory // required dependency for relationship tracking
	assetNumbers          *sync.Mutex          // shared by every registry the factory creates
	// sellers is set by NewSellerRegistryFactory. When set, a write that
	// names a seller fails unless the writer's group can see that seller,
	// as the postgres registry checks under row-level security.
	sellers *SellerRegistryFactory
	// itemTypes is set by NewItemTypeRegistryFactory. When set, a write
	// fails unless its type is one of the group's item types, as the
	// postgres registry checks inside the write's transaction.
	itemTypes *ItemTypeRegistryFactory
	// customFields is set by NewCustomFieldRegistryFactory. A write's
	// custom field values are checked against its fields; without it the
	// group has no fields, so any value is refused.
	customFields       *CustomFieldRegistryFactory
	documentReferences *DocumentReferenceRegistryFactory
}

// CommodityRegistry is a context-aware registry that can only be created through the factory
type CommodityRegistry struct {
	*Registry[models.Commodity, *models.Commodity]

	userID             string
	areaRegistry       *AreaRegistry // required dependency for relationship tracking
	sellers            *SellerRegistryFactory
	itemTypes          *ItemTypeRegistryFactory
	customFields       *CustomFieldRegistryFactory
	documentReferences *DocumentReferenceRegistryFactory
	// assetNumbers serializes every write of AssetNumber, standing in for
	// the per-group advisory lock of the postgres registry: Create holds it
	// from computing the next number until the row is stored.
	assetNumbers *sync.Mutex
}

var _ registry.CommodityRegistry = (*CommodityRegistry)(nil)
var _ registry.CommodityRegistryFactory = (*CommodityRegistryFactory)(nil)

func NewCommodityRegistryFactory(areaRegistry *AreaRegistryFactory) *CommodityRegistryFactory {
	return &CommodityRegistryFactory{
		baseCommodityRegistry: NewRegistry[models.Commodity, *models.Commodity](),
		areaRegistry:          areaRegistry,
		assetNumbers:          &sync.Mutex{},
	}
}

// Factory methods implementing registry.CommodityRegistryFactory

func (f *CommodityRegistryFactory) MustCreateUserRegistry(ctx context.Context) registry.CommodityRegistry {
	return must.Must(f.CreateUserRegistry(ctx))
}

func (f *CommodityRegistryFactory) CreateUserRegistry(ctx context.Context) (registry.CommodityRegistry, error) {
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get user ID from context", err)
	}

	// Create a new registry with user context already set
	groupID := appctx.GroupIDFromContext(ctx)
	userRegistry := &Registry[models.Commodity, *models.Commodity]{
		items:   f.baseCommodityRegistry.items, // Share the data map
		lock:    f.baseCommodityRegistry.lock,  // Share the mutex pointer
		userID:  user.ID,                       // Set user-specific userID
		groupID: groupID,                       // Set group-specific groupID
	}

	// Create user-aware area registry
	areaRegistryInterface, err := f.areaRegistry.CreateUserRegistry(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to create user area registry", err)
	}

	// Cast to concrete type for relationship management
	areaRegistry, ok := areaRegistryInterface.(*AreaRegistry)
	if !ok {
		return nil, errors.New("failed to cast area registry to concrete type")
	}

	return &CommodityRegistry{
		Registry:           userRegistry,
		userID:             user.ID,
		areaRegistry:       areaRegistry,
		sellers:            f.sellers,
		itemTypes:          f.itemTypes,
		customFields:       f.customFields,
		documentReferences: f.documentReferences,
		assetNumbers:       f.assetNumbers,
	}, nil
}

func (f *CommodityRegistryFactory) CreateServiceRegistry() registry.CommodityRegistry {
	// Create a new registry with service account context (no user filtering)
	serviceRegistry := &Registry[models.Commodity, *models.Commodity]{
		items:  f.baseCommodityRegistry.items, // Share the data map
		lock:   f.baseCommodityRegistry.lock,  // Share the mutex pointer
		userID: "",                            // Clear userID to bypass user filtering
	}

	// Create service-aware area registry
	areaRegistryInterface := f.areaRegistry.CreateServiceRegistry()

	// Cast to concrete type for relationship management
	areaRegistry, ok := areaRegistryInterface.(*AreaRegistry)
	if !ok {
		panic("areaRegistryInterface is not of type *AreaRegistry")
	}

	return &CommodityRegistry{
		Registry:           serviceRegistry,
		userID:             "", // Clear userID to bypass user filtering
		areaRegistry:       areaRegistry,
		sellers:            f.sellers,
		itemTypes:          f.itemTypes,
		customFields:       f.customFields,
		documentReferences: f.documentReferences,
		assetNumbers:       f.assetNumbers,
	}
}

// checkSeller verifies that sellerID, when set, names a seller the
// registry's group can see.
func (r *CommodityRegistry) checkSeller(ctx context.Context, sellerID *string) error {
	if sellerID == nil || r.sellers == nil {
		return nil
	}
	if _, err := r.sellers.newRegistry(r.userID, r.groupID).Get(ctx, *sellerID); err != nil {
		return errxtrace.Wrap("failed to get seller", err)
	}
	return nil
}

func (r *CommodityRegistry) Create(ctx context.Context, commodity models.Commodity) (*models.Commodity, error) {
	// Acquisition columns are server-managed (issue #1550 / #202). The only
	// legitimate writers are the migration worker (write-once on the first
	// Case-A migration) and the signature-verified #534 backup restore, which
	// reconstructs the archived pair on a fresh row by signalling it through the
	// trusted WithRestoreAcquisition context seam. Absent that signal, drop any
	// value the caller smuggled in via the JSON:API payload before persisting.
	if price, currency, ok := registry.RestoreAcquisitionFromContext(ctx); ok {
		commodity.AcquisitionPrice = &price
		commodity.AcquisitionCurrency = &currency
	} else {
		commodity.AcquisitionPrice = nil
		commodity.AcquisitionCurrency = nil
	}

	// Normalize an explicit empty area to nil (#1986): empty and nil both
	// mean unassigned, matching the postgres registry and the IS NULL filter.
	commodity.NormalizeAreaID()
	commodity.NormalizeSellerID()
	commodity.NormalizeCoverFileID()
	if err := r.checkSeller(ctx, commodity.SellerID); err != nil {
		return nil, err
	}

	// Every row written now tells an unknown price from a zero one.
	registry.NormalizeCommodityPrices(ctx, &commodity)
	commodity.LegacyZeroPrices = false

	// The trash fields belong to Trash and Restore; a new item is live.
	commodity.ClearTrashState()

	// So is the revision: a new item starts at 1.
	commodity.Revision = 1

	// The day the item was added and last changed: today unless the caller
	// carries them, as a backup restore does.
	registry.StampNewCommodity(&commodity, time.Now())

	// The asset number is server-managed, as in the postgres registry: the
	// caller's value is dropped and the number is picked while holding the
	// lock that also covers storing the row.
	r.assetNumbers.Lock()
	defer r.assetNumbers.Unlock()
	groupID := r.groupID
	if groupID == "" {
		groupID = commodity.GroupID
	}
	requested, _ := registry.RestoreAssetNumberFromContext(ctx)
	commodity.AssetNumber = new(r.pickAssetNumber(groupID, requested))

	unlockType, err := r.lockItemType(ctx, groupID, commodity.TenantID, commodity.Type)
	if err != nil {
		return nil, err
	}
	defer unlockType()

	unlockFields := r.lockCustomFields()
	defer unlockFields()
	if commodity.CustomFields, err = r.planCustomFields(groupID, "", nil, commodity.CustomFields); err != nil {
		return nil, errxtrace.Wrap("failed to create commodity", err)
	}

	// Use CreateWithUser to ensure user context is applied
	newCommodity, err := r.Registry.CreateWithUser(ctx, commodity)
	if err != nil {
		return nil, errxtrace.Wrap("failed to create commodity", err)
	}

	// Add this commodity to its parent area's commodity list — but only
	// when it has an area (issue #1986: area is optional).
	if newCommodity.AreaID != nil && *newCommodity.AreaID != "" {
		_ = r.areaRegistry.AddCommodity(ctx, *newCommodity.AreaID, newCommodity.GetID())
	}

	return newCommodity, nil
}

// lockItemType checks that slug names an item type of groupID and holds the
// item type lock for reading until the returned function is called, so a
// type delete cannot run between the check and the write.
func (r *CommodityRegistry) lockItemType(ctx context.Context, groupID, tenantID string, slug models.CommodityType) (func(), error) {
	if r.itemTypes == nil {
		return func() {}, nil
	}
	if tenantID == "" {
		if user := appctx.UserFromContext(ctx); user != nil {
			tenantID = user.TenantID
		}
	}
	return r.itemTypes.lockForItemWrite(ctx, tenantID, groupID, r.userID, slug)
}

// lockItemTypesForUpdate read-locks the item types for an update of
// commodity and reports whether its type is one of the item's group's
// types. The group comes from the registry, or for the service registry
// from the stored row.
func (r *CommodityRegistry) lockItemTypesForUpdate(ctx context.Context, commodity models.Commodity) (func(), bool) {
	if r.itemTypes == nil {
		return func() {}, true
	}
	groupID, tenantID := r.groupID, commodity.TenantID
	if stored, err := r.Registry.Get(ctx, commodity.GetID()); err == nil {
		groupID, tenantID = stored.GroupID, stored.TenantID
	}
	if tenantID == "" {
		if user := appctx.UserFromContext(ctx); user != nil {
			tenantID = user.TenantID
		}
	}
	return r.itemTypes.lockForItemUpdate(ctx, tenantID, groupID, r.userID, commodity.Type)
}

// ListByGroup returns every commodity in (tenantID, groupID), regardless
// of draft / status. The currency-migration service (#202) needs the full
// row set so the conversion sees every commodity in the group, not just
// the user-visible "in_use, non-draft" subset.
func (r *CommodityRegistry) ListByGroup(_ context.Context, tenantID, groupID string) ([]*models.Commodity, error) {
	if tenantID == "" {
		return nil, errxtrace.Wrap("tenant id is required", registry.ErrFieldRequired)
	}
	if groupID == "" {
		return nil, errxtrace.Wrap("group id is required", registry.ErrFieldRequired)
	}
	r.lock.RLock()
	defer r.lock.RUnlock()
	out := make([]*models.Commodity, 0)
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		commodity := pair.Value
		if commodity == nil {
			continue
		}
		if commodity.TenantID == tenantID && commodity.GroupID == groupID {
			out = append(out, copyOut(commodity))
		}
	}
	slices.SortStableFunc(out, func(a, b *models.Commodity) int {
		return strings.Compare(a.GetID(), b.GetID())
	})
	return out, nil
}

// GetMany returns the commodities matching ids in unspecified order.
// Missing / RLS-hidden ids are silently dropped — see the interface doc
// in registry.CommodityRegistry for the full contract. The implementation
// walks the in-memory map once, lifting ids into a set so duplicate ids
// in the caller's slice collapse to a single result row.
func (r *CommodityRegistry) GetMany(_ context.Context, ids []string) ([]*models.Commodity, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	want := make(map[string]struct{}, len(ids))
	for _, id := range ids {
		if id == "" {
			continue
		}
		want[id] = struct{}{}
	}
	if len(want) == 0 {
		return nil, nil
	}
	r.lock.RLock()
	defer r.lock.RUnlock()
	out := make([]*models.Commodity, 0, len(want))
	for id := range want {
		item, ok := r.items.Get(id)
		if !ok || item == nil {
			continue
		}
		if !r.isItemVisible(item) || item.IsTrashed() {
			continue
		}
		out = append(out, copyOut(item))
	}
	return out, nil
}

// GetNames returns the names of the items among ids, live or in Trash.
func (r *CommodityRegistry) GetNames(_ context.Context, ids []string) ([]registry.CommodityName, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	r.lock.RLock()
	defer r.lock.RUnlock()
	seen := make(map[string]bool, len(ids))
	var out []registry.CommodityName
	for _, id := range ids {
		if seen[id] {
			continue
		}
		seen[id] = true
		item, ok := r.items.Get(id)
		if !ok || item == nil || !r.isItemVisible(item) {
			continue
		}
		out = append(out, registry.CommodityName{ID: item.ID, Name: item.Name, Trashed: item.IsTrashed()})
	}
	return out, nil
}

// List returns all commodities sorted by purchase date in descending order (most recent first).
// Commodities with a nil purchase date are sorted last.
func (r *CommodityRegistry) List(ctx context.Context) ([]*models.Commodity, error) {
	commodities, err := r.Registry.List(ctx)
	if err != nil {
		return nil, err
	}

	slices.SortStableFunc(commodities, func(a, b *models.Commodity) int {
		if a.PurchaseDate == nil && b.PurchaseDate == nil {
			return 0
		}
		if a.PurchaseDate == nil {
			return 1 // nil sorts last
		}
		if b.PurchaseDate == nil {
			return -1 // nil sorts last
		}
		switch {
		case a.PurchaseDate.After(b.PurchaseDate):
			return -1
		case a.PurchaseDate.Before(b.PurchaseDate):
			return 1
		default:
			return 0
		}
	})

	return commodities, nil
}

// Delete removes ONLY the commodity row (and untracks it from its parent
// area's in-memory index). It does NOT delete the files linked to the commodity
// or their physical blobs.
//
// INVARIANT (#2121): user-initiated commodity deletes MUST go through
// services.EntityService.DeleteCommodityRecursive, which also removes the linked
// files (row + best-effort blob). See the postgres twin for the full rationale;
// the two backends behave identically.
func (r *CommodityRegistry) Delete(ctx context.Context, id string) error {
	// Pre-fetch so we know the parent area to untrack once the row is gone.
	// Like the postgres row delete, this reaches a trashed item too.
	r.lock.RLock()
	stored, ok := r.items.Get(id)
	visible := ok && r.isItemVisible(stored)
	var commodity models.Commodity
	if visible {
		commodity = *stored
	}
	r.lock.RUnlock()
	if !visible {
		return errxtrace.Wrap("failed to get commodity", registry.ErrNotFound)
	}

	if err := r.Registry.Delete(ctx, id); err != nil {
		return errxtrace.Wrap("failed to delete commodity", err)
	}
	if r.documentReferences != nil {
		r.documentReferences.dropCommodity(id)
	}
	if r.customFields != nil {
		r.customFields.dropLinksTo(id)
	}

	// Untrack from the parent area's commodity list — only after the row
	// delete succeeds (so a failed delete can't desync the area index) and
	// only when it had an area (optional since issue #1986).
	if commodity.AreaID != nil && *commodity.AreaID != "" {
		if err := r.areaRegistry.DeleteCommodity(ctx, *commodity.AreaID, id); err != nil {
			return errxtrace.Wrap("failed to delete commodity from area", err)
		}
	}

	return nil
}

// Legacy commodity-scoped attachment tracking methods (Add/Get/Delete
// for Image/Invoice/Manual) were removed under #1421 along with their
// SQL tables. Commodity attachments now live in the unified `files` table.

func (r *CommodityRegistry) Update(ctx context.Context, commodity models.Commodity) (*models.Commodity, error) {
	// Held across the read and the write so a backfill cannot number the
	// row in between and have the update store the stale empty number.
	r.assetNumbers.Lock()
	defer r.assetNumbers.Unlock()

	// The item types stay read-locked until the write, so a type delete
	// cannot move the item in between.
	unlockTypes, typeKnown := r.lockItemTypesForUpdate(ctx, commodity)
	defer unlockTypes()

	// Get the existing commodity to check if AreaID changed AND to
	// preserve the server-managed acquisition columns and asset number
	// (whatever the caller sent must be ignored).
	var oldAreaID string
	var storedRegistered models.PDate
	if existingCommodity, err := r.Registry.Get(ctx, commodity.GetID()); err == nil {
		if existingCommodity.AreaID != nil {
			oldAreaID = *existingCommodity.AreaID
		}
		storedRegistered = existingCommodity.RegisteredDate
		// A changed type must be one of the group's item types.
		if existingCommodity.Type != commodity.Type && !typeKnown {
			return nil, errxtrace.Classify(registry.ErrUnknownItemType, errx.Attrs("type", string(commodity.Type)))
		}
		unlock, err := r.carryOverStoredFields(&commodity, existingCommodity)
		defer unlock()
		if err != nil {
			return nil, err
		}
	}

	// Normalize an explicit empty area to nil (#1986) so un-assigning via "" is
	// stored as nil and the area-tracking below sees a single canonical form.
	commodity.NormalizeAreaID()
	commodity.NormalizeSellerID()
	commodity.NormalizeCoverFileID()
	if err := r.checkSeller(ctx, commodity.SellerID); err != nil {
		return nil, err
	}

	// The caller's prices tell unknown from zero, whatever the row held.
	registry.NormalizeCommodityPrices(ctx, &commodity)
	commodity.LegacyZeroPrices = false

	// The trash fields belong to Trash and Restore. The base update refuses a
	// trashed item, as the postgres registry does.
	commodity.ClearTrashState()

	// The day the item was added stays unless the caller gives one; the day
	// it was last changed is today.
	registry.StampEditedCommodity(ctx, &commodity, storedRegistered, time.Now())

	// Call the base registry's UpdateWithUser method to ensure user context is preserved
	updatedCommodity, err := r.Registry.UpdateWithUser(ctx, commodity)
	if err != nil {
		return nil, errxtrace.Wrap("failed to update commodity", err)
	}

	// Handle area registry tracking with pointer semantics (issue #1986:
	// area is optional). "" stands for "no area". The four transitions —
	// none→none, none→A, A→none (un-assign), A→B, A→A — all reduce to:
	// drop from the old area if there was one, add to the new if there is
	// one, only when they differ.
	var newAreaID string
	if updatedCommodity.AreaID != nil {
		newAreaID = *updatedCommodity.AreaID
	}
	if oldAreaID != newAreaID {
		if oldAreaID != "" {
			_ = r.areaRegistry.DeleteCommodity(ctx, oldAreaID, updatedCommodity.GetID())
		}
		if newAreaID != "" {
			_ = r.areaRegistry.AddCommodity(ctx, newAreaID, updatedCommodity.GetID())
		}
	}

	return copyOut(updatedCommodity), nil
}

// ListPaginated returns a paginated list of commodities along with the total count.
// The opts parameter narrows the result before pagination — see the doc on
// registry.CommodityListOptions for the field-by-field semantics. The total
// reflects the filtered count, not the raw row count, so the client can
// build a correct paginator.
func (r *CommodityRegistry) ListPaginated(ctx context.Context, offset, limit int, opts registry.CommodityListOptions) ([]*models.Commodity, int, error) {
	all, err := r.listCandidates(ctx, opts)
	if err != nil {
		return nil, 0, err
	}

	if offset < 0 {
		offset = 0
	}
	if limit < 0 {
		limit = 0
	}

	areas, err := r.locationAreas(ctx, opts)
	if err != nil {
		return nil, 0, err
	}
	filtered := filterCommodities(all, opts, areas)
	sortCommodities(filtered, opts)

	total := len(filtered)
	start := min(offset, total)
	end := min(start+limit, total)

	return filtered[start:end], total, nil
}

// ListIDs returns the ids of at most limit commodities opts selects.
func (r *CommodityRegistry) ListIDs(ctx context.Context, opts registry.CommodityListOptions, limit int) ([]string, error) {
	all, err := r.listCandidates(ctx, opts)
	if err != nil {
		return nil, err
	}
	areas, err := r.locationAreas(ctx, opts)
	if err != nil {
		return nil, err
	}
	filtered := filterCommodities(all, opts, areas)
	ids := make([]string, 0, min(len(filtered), max(limit, 0)))
	for _, c := range filtered {
		if len(ids) >= limit {
			break
		}
		ids = append(ids, c.ID)
	}
	return ids, nil
}

// CountTags counts the tags of the commodities opts selects.
func (r *CommodityRegistry) CountTags(ctx context.Context, opts registry.CommodityListOptions) (registry.CommodityTagCounts, error) {
	selected, err := r.selected(ctx, opts)
	if err != nil {
		return registry.CommodityTagCounts{}, err
	}
	return registry.CountCommodityTags(selected), nil
}

// CountTypes counts the types of the commodities opts selects.
func (r *CommodityRegistry) CountTypes(ctx context.Context, opts registry.CommodityListOptions) (map[models.CommodityType]int, error) {
	selected, err := r.selected(ctx, opts)
	if err != nil {
		return nil, err
	}
	return registry.CountCommodityTypes(selected), nil
}

// CountWarrantyStatuses counts the commodities opts selects per warranty
// status at opts.WarrantyNow. The filter and the counts read one clock, so
// a request that straddles midnight counts every item on the same day.
func (r *CommodityRegistry) CountWarrantyStatuses(ctx context.Context, opts registry.CommodityListOptions) (registry.CommodityWarrantyCounts, error) {
	if opts.WarrantyNow.IsZero() {
		opts.WarrantyNow = time.Now()
	}
	selected, err := r.selected(ctx, opts)
	if err != nil {
		return registry.CommodityWarrantyCounts{}, err
	}
	return registry.CountCommodityWarrantyStatuses(selected, opts.WarrantyNow), nil
}

// selected returns the commodities opts selects, unsorted.
func (r *CommodityRegistry) selected(ctx context.Context, opts registry.CommodityListOptions) ([]*models.Commodity, error) {
	all, err := r.listCandidates(ctx, opts)
	if err != nil {
		return nil, err
	}
	areas, err := r.locationAreas(ctx, opts)
	if err != nil {
		return nil, err
	}
	return filterCommodities(all, opts, areas), nil
}

func (r *CommodityRegistry) CountEach(ctx context.Context, opts []registry.CommodityListOptions) ([]int, error) {
	counts := make([]int, len(opts))
	if len(opts) == 0 {
		return counts, nil
	}
	// The live items and the items in Trash come from one read, so a live
	// and a Trash count of one batch agree on where every item is.
	live, trashed := r.liveAndTrashed()
	// One clock for the batch: the same warranty filter counts the same
	// items whichever side of midnight its turn comes.
	now := time.Now()
	for i, o := range opts {
		all := live
		if o.Trashed {
			all = trashed
		}
		if o.WarrantyNow.IsZero() {
			o.WarrantyNow = now
		}
		areas, err := r.locationAreas(ctx, o)
		if err != nil {
			return nil, err
		}
		counts[i] = len(filterCommodities(all, o, areas))
	}
	return counts, nil
}

// ListBrands returns the brands of the group's commodities, see
// registry.CountCommodityBrands.
func (r *CommodityRegistry) ListBrands(ctx context.Context, query string, limit int) ([]registry.CommodityBrandCount, error) {
	all, err := r.List(ctx)
	if err != nil {
		return nil, err
	}
	return registry.CountCommodityBrands(all, query, limit), nil
}

// listCandidates returns the rows the filters of opts run over: the live
// items, or with opts.Trashed the items in Trash.
func (r *CommodityRegistry) listCandidates(ctx context.Context, opts registry.CommodityListOptions) ([]*models.Commodity, error) {
	if opts.Trashed {
		return r.trashedItems(func(*models.Commodity) bool { return true }), nil
	}
	return r.List(ctx)
}

// filterCommodities applies the predicate fields of opts in-memory. Empty
// slice/string fields are no-ops, matching the documented "zero-value =
// no filter" contract. areas holds the IDs of the areas in opts.LocationID,
// see locationAreas; it is not read without a LocationID.
func filterCommodities(in []*models.Commodity, opts registry.CommodityListOptions, areas map[string]struct{}) []*models.Commodity {
	out := make([]*models.Commodity, 0, len(in))
	terms := registry.SplitSearchTerms(opts.Search)
	now := opts.WarrantyNow
	if now.IsZero() {
		now = time.Now()
	}
	// Lift OpenLoanCommodityIDs and PhotoCommodityIDs into sets ONCE per
	// call so the per-row membership checks are O(1) instead of
	// O(len(ids)). slices.Contains in the inner loop would otherwise make
	// filterCommodities quadratic on the number of IDs.
	sets := matchSets{areas: areas}
	if opts.LentOut != nil {
		sets.open = idSet(opts.OpenLoanCommodityIDs)
	}
	if opts.NoPhoto {
		sets.photos = idSet(opts.PhotoCommodityIDs)
	}
	for _, c := range in {
		if c == nil || !commodityMatches(c, opts, terms, now, sets) {
			continue
		}
		out = append(out, c)
	}
	return out
}

// commodityMatches reports whether c passes every active predicate in
// opts. Each branch returns false on miss; reaching the end means the
// row should ship in the result. Split out of filterCommodities so the
// outer loop body stays under the gocognit threshold. `openSet` is the
// pre-computed map form of OpenLoanCommodityIDs lifted by the caller
// to keep the LentOut membership check O(1) per row.
// commodityMatchesDefaultView applies the default view's hiding rules.
func commodityMatchesDefaultView(c *models.Commodity, opts registry.CommodityListOptions) bool {
	// Default view hides drafts. The explicit Statuses filter never
	// overrides this — drafts are orthogonal to status.
	if !opts.IncludeInactive && c.Draft {
		return false
	}
	// Default view also hides non-in_use commodities, but only when
	// the caller hasn't explicitly chosen which statuses to show.
	// Setting `IncludeInactive=false` + `Statuses=["sold"]` is a
	// supported "show drafts-excluded sold items" combination.
	return opts.IncludeInactive || len(opts.Statuses) > 0 || c.Status == models.CommodityStatusInUse
}

// commodityMatchesSeller applies the SellerIDs filter (#2804): no IDs keep
// every item, otherwise the item's seller has to be one of them.
func commodityMatchesSeller(c *models.Commodity, sellerIDs []string) bool {
	if len(sellerIDs) == 0 {
		return true
	}
	return c.SellerID != nil && slices.Contains(sellerIDs, *c.SellerID)
}

// commodityMatchesArea applies the AreaID / Unassigned filter (issue #1986). An
// explicit AreaID wins over Unassigned; Unassigned alone keeps only area-less
// rows. No filter set → always matches.
func commodityMatchesArea(c *models.Commodity, opts registry.CommodityListOptions) bool {
	switch {
	case opts.AreaID != "":
		return c.AreaID != nil && *c.AreaID == opts.AreaID
	case opts.Unassigned:
		return c.AreaID == nil || *c.AreaID == ""
	default:
		return true
	}
}

// commodityMatchesLocation applies the LocationID filter (#2897): no location
// keeps every item, otherwise the item's area has to be one of the location's
// areas. An item without an area is in no location.
func commodityMatchesLocation(c *models.Commodity, locationID string, areas map[string]struct{}) bool {
	if locationID == "" {
		return true
	}
	if c.AreaID == nil {
		return false
	}
	_, ok := areas[*c.AreaID]
	return ok
}

// locationAreas returns the IDs of the areas in opts.LocationID, read from
// the area registry, which keeps the areas of the caller's group only. The
// set is empty when no location is asked for or the location has no areas.
func (r *CommodityRegistry) locationAreas(ctx context.Context, opts registry.CommodityListOptions) (map[string]struct{}, error) {
	out := make(map[string]struct{})
	if opts.LocationID == "" {
		return out, nil
	}
	all, err := r.areaRegistry.List(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to list areas", err)
	}
	for _, a := range all {
		if a.LocationID == opts.LocationID {
			out[a.ID] = struct{}{}
		}
	}
	return out, nil
}

// matchSets are the ID sets filterCommodities lifts out of the options,
// plus the areas of the location filter.
type matchSets struct {
	areas  map[string]struct{}
	open   map[string]struct{}
	photos map[string]struct{}
}

func idSet(ids []string) map[string]struct{} {
	out := make(map[string]struct{}, len(ids))
	for _, id := range ids {
		out[id] = struct{}{}
	}
	return out
}

func commodityMatches(c *models.Commodity, opts registry.CommodityListOptions, terms []string, now time.Time, sets matchSets) bool {
	if !commodityMatchesDefaultView(c, opts) {
		return false
	}
	if opts.DraftsOnly && !c.Draft {
		return false
	}
	if len(opts.Types) > 0 && !slices.Contains(opts.Types, c.Type) {
		return false
	}
	if len(opts.Statuses) > 0 && !slices.Contains(opts.Statuses, c.Status) {
		return false
	}
	if !commodityMatchesArea(c, opts) || !commodityMatchesLocation(c, opts.LocationID, sets.areas) {
		return false
	}
	if !commodityMatchesSeller(c, opts.SellerIDs) {
		return false
	}
	if _, ok := registry.MatchCommoditySearch(c, terms, opts.SearchTagLabels, opts.SearchCustomFields); !ok {
		return false
	}
	if !opts.Tags.Matches(c.Tags) {
		return false
	}
	if !commodityMatchesWarranty(c, opts, now) {
		return false
	}
	if !matchesLentOut(c, opts.LentOut, sets.open) {
		return false
	}
	return commodityMatchesMissing(c, opts, sets.photos)
}

// commodityMatchesWarranty applies the warranty filters: the status computed
// at now, and the end date bounds. An item without an end date (missing or
// empty) is outside every bound.
func commodityMatchesWarranty(c *models.Commodity, opts registry.CommodityListOptions, now time.Time) bool {
	if len(opts.WarrantyStatuses) > 0 {
		st := models.ComputeWarrantyStatus(c.WarrantyExpiresAt, now)
		if !slices.Contains(opts.WarrantyStatuses, registry.WarrantyStatusFilter(st)) {
			return false
		}
	}
	if opts.WarrantyExpiresBefore == "" && opts.WarrantyExpiresFrom == "" {
		return true
	}
	exp := pdateString(c.WarrantyExpiresAt)
	if exp == "" {
		return false
	}
	if opts.WarrantyExpiresBefore != "" && exp >= opts.WarrantyExpiresBefore {
		return false
	}
	return opts.WarrantyExpiresFrom == "" || exp >= opts.WarrantyExpiresFrom
}

// commodityMatchesMissing applies the missing-data filters: no photo (by
// the pre-resolved set of items with one), an unknown purchase price and an
// unknown purchase date. A known zero price is a price (#2813).
func commodityMatchesMissing(c *models.Commodity, opts registry.CommodityListOptions, photos map[string]struct{}) bool {
	if opts.NoPhoto {
		if _, has := photos[c.ID]; has {
			return false
		}
	}
	if opts.NoPurchasePrice && c.OriginalPrice != nil {
		return false
	}
	if opts.NoPurchaseDate && pdateString(c.PurchaseDate) != "" {
		return false
	}
	for _, f := range opts.CustomFields {
		if !f.Matches(c.CustomFields) {
			return false
		}
	}
	return true
}

// matchesLentOut evaluates the LentOut predicate against the pre-computed
// open-loan ID set. Returns true when LentOut is nil (no filter) so the
// caller can compose this with the other branches without an additional
// nil-guard. Split out of commodityMatches to keep that function under
// the gocyclo threshold; the set is built once per ListPaginated in
// filterCommodities so this stays O(1) per row.
func matchesLentOut(c *models.Commodity, lentOut *bool, openSet map[string]struct{}) bool {
	if lentOut == nil {
		return true
	}
	_, open := openSet[c.ID]
	return open == *lentOut
}

// pdateString unwraps the PDate pointer to its underlying ISO string,
// returning "" for nil. Date strings are zero-padded ISO ("2026-04-30")
// so lexicographic comparison matches chronological order.
func pdateString(d models.PDate) string {
	if d == nil {
		return ""
	}
	return string(*d)
}

// sortCommodities orders the slice in place. Invalid SortField falls back
// to CommoditySortName ascending, matching the historical behaviour of
// the unfiltered ListPaginated. Sort is stable so ties preserve insertion
// order, which keeps page-to-page navigation deterministic.
//
// An unknown date or price sorts after every known one in both directions,
// matching the NULLS LAST ordering of the postgres backend.
//
// A CustomFieldSort orders by the item's value for the field instead, items
// without one last in both directions.
func sortCommodities(items []*models.Commodity, opts registry.CommodityListOptions) {
	if s := opts.CustomFieldSort; s != nil && registry.CustomFieldSortable(s.Type) {
		slices.SortStableFunc(items, func(a, b *models.Commodity) int {
			c, aUnset, bUnset := s.Compare(a.CustomFields, b.CustomFields)
			if u := unknownLast(aUnset, bUnset); u != 0 {
				return u
			}
			if c == 0 {
				c = strings.Compare(a.GetID(), b.GetID())
			}
			if opts.SortDesc {
				return -c
			}
			return c
		})
		return
	}
	field := opts.SortField
	if !field.IsValid() {
		field = registry.CommoditySortName
	}
	cmp := func(a, b *models.Commodity) int {
		c, unknown := compareCommodityField(field, a, b)
		if unknown {
			return c
		}
		if c == 0 {
			c = strings.Compare(a.GetID(), b.GetID())
		}
		if opts.SortDesc {
			return -c
		}
		return c
	}
	slices.SortStableFunc(items, cmp)
}

// compareCommodityField compares a and b by field, ascending. unknown is
// true when exactly one of them has no value: c then puts the one without a
// value last, in either sort direction.
func compareCommodityField(field registry.CommoditySortField, a, b *models.Commodity) (c int, unknown bool) {
	switch field {
	case registry.CommoditySortRegisteredDate:
		return compareOptionalDates(pdateString(a.RegisteredDate), pdateString(b.RegisteredDate))
	case registry.CommoditySortPurchaseDate:
		return compareOptionalDates(pdateString(a.PurchaseDate), pdateString(b.PurchaseDate))
	case registry.CommoditySortWarrantyExpiresAt:
		return compareOptionalDates(pdateString(a.WarrantyExpiresAt), pdateString(b.WarrantyExpiresAt))
	case registry.CommoditySortCurrentPrice:
		if u := unknownLast(a.CurrentPrice == nil, b.CurrentPrice == nil); u != 0 {
			return u, true
		}
		return comparePrices(a.CurrentPrice, b.CurrentPrice), false
	case registry.CommoditySortOriginalPrice:
		if u := unknownLast(a.OriginalPrice == nil, b.OriginalPrice == nil); u != 0 {
			return u, true
		}
		return comparePrices(a.OriginalPrice, b.OriginalPrice), false
	case registry.CommoditySortCount:
		return a.Count - b.Count, false
	default: // CommoditySortName
		return strings.Compare(strings.ToLower(a.Name), strings.ToLower(b.Name)), false
	}
}

// compareOptionalDates compares two YYYY-MM-DD strings, an empty one last.
func compareOptionalDates(a, b string) (c int, unknown bool) {
	if u := unknownLast(a == "", b == ""); u != 0 {
		return u, true
	}
	return strings.Compare(a, b), false
}

// unknownLast orders an unknown value after a known one regardless of the
// sort direction. It returns 0 when both are known, and also when both are
// unknown, leaving the tie to the caller's id tiebreaker.
func unknownLast(aUnknown, bUnknown bool) int {
	switch {
	case aUnknown == bUnknown:
		return 0
	case aUnknown:
		return 1
	default:
		return -1
	}
}

// comparePrices compares two prices, treating two unknown ones as equal.
// Callers order unknown against known with unknownLast first.
func comparePrices(a, b *decimal.Decimal) int {
	if a == nil || b == nil {
		return 0
	}
	return a.Cmp(*b)
}

// Enhanced methods with simplified in-memory implementations

// SearchByTags searches commodities by tags using in-memory filtering
func (r *CommodityRegistry) SearchByTags(ctx context.Context, tags []string, operator registry.TagOperator) ([]*models.Commodity, error) {
	commodities, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	var filtered []*models.Commodity
	for _, commodity := range commodities {
		if r.matchesTags(commodity.Tags, tags, operator) {
			filtered = append(filtered, commodity)
		}
	}

	return filtered, nil
}

// matchesTags checks if commodity tags match the search criteria
func (r *CommodityRegistry) matchesTags(commodityTags []string, searchTags []string, operator registry.TagOperator) bool {
	if len(searchTags) == 0 {
		return true
	}

	switch operator {
	case registry.TagOperatorAND:
		for _, searchTag := range searchTags {
			found := false
			for _, commodityTag := range commodityTags {
				if strings.EqualFold(commodityTag, searchTag) {
					found = true
					break
				}
			}
			if !found {
				return false
			}
		}
		return true
	case registry.TagOperatorOR:
		for _, searchTag := range searchTags {
			for _, commodityTag := range commodityTags {
				if strings.EqualFold(commodityTag, searchTag) {
					return true
				}
			}
		}
		return false
	default:
		return false
	}
}

// FindSimilar finds similar commodities using simple name comparison (simplified)
func (r *CommodityRegistry) FindSimilar(ctx context.Context, commodityID string, threshold float64) ([]*models.Commodity, error) {
	// Get the reference commodity
	refCommodity, err := r.Registry.Get(ctx, commodityID)
	if err != nil {
		return nil, err
	}

	commodities, err := r.Registry.List(ctx)
	if err != nil {
		return nil, err
	}

	var similar []*models.Commodity
	refName := strings.ToLower(refCommodity.Name)

	for _, commodity := range commodities {
		if commodity.ID == commodityID {
			continue
		}

		// Simple similarity check based on common words
		commodityName := strings.ToLower(commodity.Name)
		if r.calculateSimpleSimilarity(refName, commodityName) > threshold {
			similar = append(similar, commodity)
		}
	}

	return similar, nil
}

// calculateSimpleSimilarity calculates a simple similarity score between two strings
func (r *CommodityRegistry) calculateSimpleSimilarity(s1, s2 string) float64 {
	words1 := strings.Fields(s1)
	words2 := strings.Fields(s2)

	if len(words1) == 0 || len(words2) == 0 {
		return 0.0
	}

	commonWords := 0
	for _, word1 := range words1 {
		if slices.Contains(words2, word1) {
			commonWords++
		}
	}

	// Simple similarity score: common words / max words
	maxWords := max(len(words2), len(words1))

	return float64(commonWords) / float64(maxWords)
}

// FullTextSearch performs simple text search on commodities (simplified)
func (r *CommodityRegistry) FullTextSearch(ctx context.Context, query string, options ...registry.SearchOption) ([]*models.Commodity, error) {
	commodities, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	query = strings.ToLower(query)
	var filtered []*models.Commodity

	for _, commodity := range commodities {
		if strings.Contains(strings.ToLower(commodity.Name), query) ||
			strings.Contains(strings.ToLower(commodity.ShortName), query) ||
			strings.Contains(strings.ToLower(commodity.Comments), query) ||
			strings.Contains(strings.ToLower(commodity.SerialNumber), query) {
			filtered = append(filtered, commodity)
		}
	}

	// Apply options
	opts := &registry.SearchOptions{Limit: len(filtered)}
	for _, opt := range options {
		opt(opts)
	}

	if opts.Offset > 0 && opts.Offset < len(filtered) {
		filtered = filtered[opts.Offset:]
	}
	if opts.Limit > 0 && opts.Limit < len(filtered) {
		filtered = filtered[:opts.Limit]
	}

	return filtered, nil
}

// AggregateByArea aggregates commodities by area (simplified)
func (r *CommodityRegistry) AggregateByArea(ctx context.Context, groupBy []string) ([]registry.AggregationResult, error) {
	commodities, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	areaMap := make(map[string][]float64)
	for _, commodity := range commodities {
		if commodity.Draft {
			continue
		}
		// Area is optional (issue #1986): unassigned commodities have no
		// area to aggregate under, so skip them.
		if commodity.AreaID == nil || *commodity.AreaID == "" {
			continue
		}
		known, ok := knownPurchasePrice(commodity)
		if !ok {
			// No known purchase price: the aggregate leaves it out
			// rather than counting it as zero.
			continue
		}
		price, _ := known.Float64()
		areaMap[*commodity.AreaID] = append(areaMap[*commodity.AreaID], price)
	}

	var results []registry.AggregationResult
	for areaID, prices := range areaMap {
		count := len(prices)
		var sum, avg float64
		for _, price := range prices {
			sum += price
		}
		if count > 0 {
			avg = sum / float64(count)
		}

		result := registry.AggregationResult{
			GroupBy: map[string]any{"area_id": areaID},
			Count:   count,
			Avg:     map[string]float64{"price": avg},
			Sum:     map[string]float64{"price": sum},
		}
		results = append(results, result)
	}

	return results, nil
}

// CountByStatus counts commodities by status (simplified)
func (r *CommodityRegistry) CountByStatus(ctx context.Context) (map[string]int, error) {
	commodities, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	result := make(map[string]int)
	for _, commodity := range commodities {
		result[string(commodity.Status)]++
	}

	return result, nil
}

// CountByType counts commodities by type (simplified)
func (r *CommodityRegistry) CountByType(ctx context.Context) (map[string]int, error) {
	commodities, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	result := make(map[string]int)
	for _, commodity := range commodities {
		result[string(commodity.Type)]++
	}

	return result, nil
}

// FindByPriceRange finds commodities within a price range (simplified)
func (r *CommodityRegistry) FindByPriceRange(ctx context.Context, minPrice, maxPrice float64, currency string) ([]*models.Commodity, error) {
	commodities, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	var filtered []*models.Commodity
	for _, commodity := range commodities {
		known, ok := knownPurchasePrice(commodity)
		if !ok {
			// An unknown price is in no range.
			continue
		}
		price, _ := known.Float64()

		// Check currency if specified
		if currency != "" && string(commodity.OriginalPriceCurrency) != currency {
			continue
		}

		if price >= minPrice && price <= maxPrice {
			filtered = append(filtered, commodity)
		}
	}

	return filtered, nil
}

// FindByDateRange finds commodities within a date range (simplified)
func (r *CommodityRegistry) FindByDateRange(ctx context.Context, startDate, endDate string) ([]*models.Commodity, error) {
	commodities, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	start, err := time.Parse("2006-01-02", startDate)
	if err != nil {
		return nil, errxtrace.Wrap("invalid start date format", err)
	}

	end, err := time.Parse("2006-01-02", endDate)
	if err != nil {
		return nil, errxtrace.Wrap("invalid end date format", err)
	}

	var filtered []*models.Commodity
	for _, commodity := range commodities {
		if commodity.PurchaseDate != nil {
			purchaseDate, err := time.Parse("2006-01-02", string(*commodity.PurchaseDate))
			if err != nil {
				continue
			}
			if (purchaseDate.Equal(start) || purchaseDate.After(start)) &&
				(purchaseDate.Equal(end) || purchaseDate.Before(end)) {
				filtered = append(filtered, commodity)
			}
		}
	}

	return filtered, nil
}

// knownPurchasePrice returns the converted purchase price when it is known,
// otherwise the original one, and false when neither is known.
func knownPurchasePrice(commodity *models.Commodity) (decimal.Decimal, bool) {
	if commodity.ConvertedOriginalPrice != nil {
		return *commodity.ConvertedOriginalPrice, true
	}
	if commodity.OriginalPrice != nil {
		return *commodity.OriginalPrice, true
	}
	return decimal.Zero, false
}

// FindBySerialNumbers finds commodities by serial numbers (simplified)
func (r *CommodityRegistry) FindBySerialNumbers(ctx context.Context, serialNumbers []string) ([]*models.Commodity, error) {
	commodities, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	var filtered []*models.Commodity
	for _, commodity := range commodities {
		// Check main serial number
		if slices.Contains(serialNumbers, commodity.SerialNumber) {
			filtered = append(filtered, commodity)
		}

		// Check extra serial numbers
		for _, extraSerial := range commodity.ExtraSerialNumbers {
			if slices.Contains(serialNumbers, extraSerial) {
				filtered = append(filtered, commodity)
			}
		}
	}

	return filtered, nil
}

// carryOverStoredFields prepares an update of existing: it keeps the
// server-managed acquisition columns and asset number, and plans the custom
// field values against the stored ones. The returned function releases the
// custom field lock; the caller defers it whether or not an error is
// returned.
func (r *CommodityRegistry) carryOverStoredFields(commodity, existing *models.Commodity) (func(), error) {
	commodity.AcquisitionPrice = clonePtr(existing.AcquisitionPrice)
	commodity.AcquisitionCurrency = clonePtr(existing.AcquisitionCurrency)
	commodity.AssetNumber = clonePtr(existing.AssetNumber)
	commodity.UnsetEchoedLegacyZeros(existing)

	unlock := r.lockCustomFields()
	values, err := r.planCustomFields(existing.GroupID, existing.ID, existing.CustomFields, commodity.CustomFields)
	if err != nil {
		return unlock, errxtrace.Wrap("failed to update commodity", err)
	}
	commodity.CustomFields = values
	return unlock, nil
}

// lockCustomFields holds the custom field lock for reading until the
// returned function is called, see CustomFieldRegistryFactory.
func (r *CommodityRegistry) lockCustomFields() func() {
	if r.customFields == nil {
		return func() {}
	}
	return r.customFields.lockForItemWrite()
}

// planCustomFields checks the custom field values input of a write to the
// item selfID of groupID, which has the values stored, and returns the
// values the item has after the write, by the rules of
// registry.PlanCustomFieldWrite. A nil input keeps stored. The caller holds
// the custom field lock.
func (r *CommodityRegistry) planCustomFields(groupID, selfID string, stored, input models.CustomFieldValues) (models.CustomFieldValues, error) {
	if input == nil {
		return stored, nil
	}
	defs := map[string]*models.CustomFieldDefinition{}
	if r.customFields != nil {
		defs = r.customFields.fieldsByID(groupID, slices.Collect(maps.Keys(input)))
	}
	plan, err := registry.PlanCustomFieldWrite(selfID, defs, stored, input, func(id string) (registry.LinkedItemState, error) {
		r.lock.RLock()
		defer r.lock.RUnlock()
		c, ok := r.items.Get(id)
		if !ok || c.GroupID != groupID {
			return registry.LinkedItemState{}, nil
		}
		return registry.LinkedItemState{Exists: true, Trashed: c.IsTrashed()}, nil
	})
	if err != nil {
		return nil, err
	}
	return registry.ApplyCustomFieldWritePlan(stored, plan, defs), nil
}
