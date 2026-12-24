package memory

import (
	"context"
	"errors"
	"slices"
	"sort"
	"strings"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// FileRegistryFactory creates FileRegistry instances with proper context
type FileRegistryFactory struct {
	baseFileRegistry *Registry[models.FileEntity, *models.FileEntity]
	links            *fileLinkStore

	// Sibling factories for attachment search and ListOrphanCandidates:
	// "does the entity this file is linked to still exist?". Postgres asks
	// that with a SQL anti-join; the memory backend has no planner, so it
	// has to hold the other registries. Wired by NewFactorySet via
	// SetLinkedEntityFactories; nil for a bare NewFileRegistryFactory()
	// (unit tests that only exercise the file table), in which case
	// ListOrphanCandidates FAILS CLOSED with an error rather than
	// reporting "the entity is gone" on no evidence.
	commodityFactory *CommodityRegistryFactory
	areaFactory      *AreaRegistryFactory
	locationFactory  *LocationRegistryFactory
}

// FileRegistry is a context-aware registry that can only be created through the factory
type FileRegistry struct {
	*Registry[models.FileEntity, *models.FileEntity]

	userID string
	links  *fileLinkStore

	// Shared with ListOrphanCandidates and the attachment name search.
	commodityFactory *CommodityRegistryFactory
	areaFactory      *AreaRegistryFactory
	locationFactory  *LocationRegistryFactory
}

var _ registry.FileRegistry = (*FileRegistry)(nil)
var _ registry.FileRegistryFactory = (*FileRegistryFactory)(nil)

func NewFileRegistryFactory() *FileRegistryFactory {
	return &FileRegistryFactory{
		baseFileRegistry: NewRegistry[models.FileEntity, *models.FileEntity](),
		links:            newFileLinkStore(),
	}
}

// SetLinkedEntityFactories wires the sibling registries attachment search
// uses for linked names and the orphan-candidate
// scan (#2237) probes for existence. Called once from NewFactorySet, after
// all three factories exist. Leaving them unset is safe: ListOrphanCandidates
// refuses to run rather than mis-report a live entity as missing.
func (f *FileRegistryFactory) SetLinkedEntityFactories(
	commodity *CommodityRegistryFactory,
	area *AreaRegistryFactory,
	location *LocationRegistryFactory,
) {
	f.commodityFactory = commodity
	f.areaFactory = area
	f.locationFactory = location
}

// Factory methods implementing registry.FileRegistryFactory

func (f *FileRegistryFactory) MustCreateUserRegistry(ctx context.Context) registry.FileRegistry {
	return must.Must(f.CreateUserRegistry(ctx))
}

func (f *FileRegistryFactory) CreateUserRegistry(ctx context.Context) (registry.FileRegistry, error) {
	return f.createUserFileRegistry(ctx)
}

// createUserFileRegistry is CreateUserRegistry with the concrete type, for
// the memory registries that need the unexported link helpers.
func (f *FileRegistryFactory) createUserFileRegistry(ctx context.Context) (*FileRegistry, error) {
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get user from context", err)
	}

	// Create a new registry with user context already set
	groupID := appctx.GroupIDFromContext(ctx)
	userRegistry := &Registry[models.FileEntity, *models.FileEntity]{
		items:   f.baseFileRegistry.items, // Share the data map
		lock:    f.baseFileRegistry.lock,  // Share the mutex pointer
		userID:  user.ID,                  // Set user-specific userID
		groupID: groupID,                  // Set group-specific groupID
	}

	return &FileRegistry{
		Registry:         userRegistry,
		userID:           user.ID,
		links:            f.links,
		commodityFactory: f.commodityFactory,
		areaFactory:      f.areaFactory,
		locationFactory:  f.locationFactory,
	}, nil
}

func (f *FileRegistryFactory) CreateServiceRegistry() registry.FileRegistry {
	// Create a new registry with service account context (no user filtering)
	serviceRegistry := &Registry[models.FileEntity, *models.FileEntity]{
		items:  f.baseFileRegistry.items, // Share the data map
		lock:   f.baseFileRegistry.lock,  // Share the mutex pointer
		userID: "",                       // Clear userID to bypass user filtering
	}

	return &FileRegistry{
		Registry:         serviceRegistry,
		userID:           "", // Clear userID to bypass user filtering
		links:            f.links,
		commodityFactory: f.commodityFactory,
		areaFactory:      f.areaFactory,
		locationFactory:  f.locationFactory,
	}
}

func (r *FileRegistry) ListByType(ctx context.Context, fileType models.FileType) ([]*models.FileEntity, error) {
	allFiles, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	var filtered []*models.FileEntity
	for _, file := range allFiles {
		if file.Type == fileType {
			filtered = append(filtered, file)
		}
	}

	return filtered, nil
}

// fileMatchesEnumFilters returns true when the file passes every
// non-nil enum-style filter (type, category, linked-entity pair).
// linkedEntityType + linkedEntityID must both be non-nil to apply;
// either alone is treated as "no filter" to mirror the postgres path.
func fileMatchesEnumFilters(file *models.FileEntity, fileType *models.FileType, fileCategory *models.FileCategory, linkedEntityType, linkedEntityID *string) bool {
	if fileType != nil && file.Type != *fileType {
		return false
	}
	if fileCategory != nil && file.Category != *fileCategory {
		return false
	}
	if linkedEntityType != nil && linkedEntityID != nil {
		if file.LinkTo(*linkedEntityType, *linkedEntityID) == nil {
			return false
		}
	}
	return true
}

// sortFilesNewestFirst puts files in the order the postgres registry returns
// them: newest first, then by id. The base Registry.List returns insertion
// order, and the Files page and its record-to-record walk expect the same
// order from both backends.
func sortFilesNewestFirst(files []*models.FileEntity) {
	slices.SortStableFunc(files, func(a, b *models.FileEntity) int {
		if c := b.CreatedAt.Compare(a.CreatedAt); c != 0 {
			return c
		}
		return strings.Compare(b.ID, a.ID)
	})
}

//nolint:gocognit // TODO: refactor
func (r *FileRegistry) Search(ctx context.Context, query string, fileType *models.FileType, fileCategory *models.FileCategory, tags []string, linkedEntityType, linkedEntityID *string) ([]*models.FileEntity, error) {
	allFiles, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	query = strings.ToLower(query)
	var filtered []*models.FileEntity
	var namesFor pickerRegistries
	// The names belong to the group of the caller. Service mode has none, and
	// neither has a file registry that stands alone.
	byName := query != "" && r.groupID != "" && r.commodityFactory != nil
	if byName {
		if namesFor, err = r.pickerRegistries(ctx); err != nil {
			return nil, err
		}
	}

	for _, file := range allFiles {
		// Filter by type / category / linked-entity if specified. Each
		// helper returns true when the file passes; collapses what would
		// otherwise be three early-return guards into a single check and
		// keeps the surrounding cyclomatic complexity manageable.
		if !fileMatchesEnumFilters(file, fileType, fileCategory, linkedEntityType, linkedEntityID) {
			continue
		}

		// Filter by tags if specified
		if len(tags) > 0 {
			hasAllTags := true
			for _, requiredTag := range tags {
				found := false
				for _, fileTag := range file.Tags {
					if strings.EqualFold(fileTag, requiredTag) {
						found = true
						break
					}
				}
				if !found {
					hasAllTags = false
					break
				}
			}
			if !hasAllTags {
				continue
			}
		}

		if query != "" && !fileHasText(file, query) && (!byName || !namesFor.linkedNameContains(ctx, file, query)) {
			continue
		}

		filtered = append(filtered, file)
	}

	sortFilesNewestFirst(filtered)
	return filtered, nil
}

// fileHasText reports whether the file's own text contains the lowercase query.
func fileHasText(file *models.FileEntity, query string) bool {
	for _, text := range []string{file.Title, file.Description, file.Path, file.OriginalPath} {
		if strings.Contains(strings.ToLower(text), query) {
			return true
		}
	}
	return false
}

func (r *FileRegistry) ListPaginated(ctx context.Context, offset, limit int, fileType *models.FileType, fileCategory *models.FileCategory, linkedEntityType, linkedEntityID *string) ([]*models.FileEntity, int, error) {
	allFiles, err := r.List(ctx)
	if err != nil {
		return nil, 0, err
	}

	if fileType != nil || fileCategory != nil || (linkedEntityType != nil && linkedEntityID != nil) {
		filtered := allFiles[:0:0]
		for _, file := range allFiles {
			if !fileMatchesEnumFilters(file, fileType, fileCategory, linkedEntityType, linkedEntityID) {
				continue
			}
			filtered = append(filtered, file)
		}
		allFiles = filtered
	}

	sortFilesNewestFirst(allFiles)

	total := len(allFiles)

	// Apply pagination
	start := min(offset, total)

	end := min(start+limit, total)

	paginatedFiles := allFiles[start:end]
	return paginatedFiles, total, nil
}

// CountByCategory aggregates files matching the same filters as Search,
// grouped by Category. Always returns all four buckets (zero-filled),
// keeping the response shape stable for the FE tile renderer. The second
// returned map carries per-category byte totals (sum of size_bytes); the
// FE uses it to render the cumulative "{N} files · {Y} total" footer.
func (r *FileRegistry) CountByCategory(ctx context.Context, query string, fileType *models.FileType, tags []string, linkedEntityType, linkedEntityID *string) (map[models.FileCategory]int, map[models.FileCategory]int64, error) {
	files, err := r.Search(ctx, query, fileType, nil, tags, linkedEntityType, linkedEntityID)
	if err != nil {
		return nil, nil, err
	}

	counts := map[models.FileCategory]int{
		models.FileCategoryImages:    0,
		models.FileCategoryDocuments: 0,
		models.FileCategoryOther:     0,
	}
	bytes := map[models.FileCategory]int64{
		models.FileCategoryImages:    0,
		models.FileCategoryDocuments: 0,
		models.FileCategoryOther:     0,
	}
	for _, file := range files {
		counts[file.Category]++
		bytes[file.Category] += file.SizeBytes
	}
	return counts, bytes, nil
}

// ListPendingSizeBackfill mirrors the postgres method — returns up to
// limit files where size_bytes == 0. The memory backend doesn't have a
// SQL planner so we iterate; production hits the postgres path. Runs
// in service mode (the backfill is RLS-blind).
func (r *FileRegistry) ListPendingSizeBackfill(_ context.Context, limit int) ([]*models.FileEntity, error) {
	if limit <= 0 {
		return nil, nil
	}
	var pending []*models.FileEntity
	r.lock.RLock()
	defer r.lock.RUnlock()
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		file := pair.Value
		if file == nil || file.File == nil {
			continue
		}
		if file.SizeBytes != 0 {
			continue
		}
		pending = append(pending, copyOut(file))
		if len(pending) >= limit {
			break
		}
	}
	return pending, nil
}

// SetSize mirrors the postgres method.
func (r *FileRegistry) SetSize(_ context.Context, id string, sizeBytes int64) error {
	r.lock.Lock()
	defer r.lock.Unlock()
	f, ok := r.items.Get(id)
	if !ok || f.File == nil || f.SizeBytes != 0 {
		return nil
	}
	nf := *f.File
	nf.SizeBytes = sizeBytes
	next := *f
	next.File = &nf
	r.items.Set(id, &next)
	return nil
}

// orphanCandidateLinkTypes is the positive ALLOWLIST of link entity types the
// orphan-file GC (#2237) understands. It mirrors the IN (...) list in the
// postgres ListOrphanCandidates query verbatim, and it is an allowlist on
// purpose:
//
//   - no link  → a STANDALONE file. First-class since #2235 — it has no link,
//     so it can never have a DANGLING one. Excluded structurally.
//   - "export" → the backup subsystem's own artifact, with its own lifecycle.
//     Excluded structurally, so the `deleted_at IS NULL` filter on the exports
//     registry can never be misread as "the export is gone".
//   - anything else (a future link type; the registries do NOT enforce
//     models.FileEntity.ValidateWithContext, so the DB is a superset of the
//     validator's enumeration) → excluded, fails closed.
var orphanCandidateLinkTypes = map[string]bool{
	"commodity": true,
	"area":      true,
	"location":  true,
}

// ListOrphanCandidates mirrors the postgres method — files with at least one
// link, every link in the allowlist, older than olderThan and pointing at an
// entity that no longer exists, with BOTH file timestamps older than olderThan
// (#2237). The memory backend has no SQL planner, so the anti-join is Get
// probes against the sibling service registries.
//
// Runs in service mode (the GC is RLS-blind by necessity: a file may be
// legitimately linked to an entity in another group, and a group-scoped probe
// would read that LIVE entity as missing). Fails closed when the sibling
// factories were never wired.
func (r *FileRegistry) ListOrphanCandidates(ctx context.Context, olderThan time.Time, after registry.OrphanCandidateCursor, limit int) ([]*models.FileEntity, error) {
	if limit <= 0 {
		return nil, nil
	}
	if r.commodityFactory == nil || r.areaFactory == nil || r.locationFactory == nil {
		// No evidence available ⇒ no deletions. Never guess.
		return nil, errxtrace.Classify(registry.ErrFieldRequired,
			errx.Attrs("field_name", "linkedEntityFactories"))
	}

	// Snapshot the shape-eligible rows under the read lock, then probe the
	// sibling registries with the lock released (they own their own mutexes;
	// this just keeps the critical section short and honest).
	var shortlist []*models.FileEntity
	r.lock.RLock()
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		file := pair.Value
		if file == nil || file.IsTrashed() {
			continue // a trashed file belongs to the Trash purge, not to this GC
		}
		links := r.links.byFile[file.ID]
		if !orphanShapeEligible(links, olderThan) {
			continue // standalone (#2235), export, unknown type, malformed or young link: never a candidate
		}
		if !file.CreatedAt.Before(olderThan) || !file.UpdatedAt.Before(olderThan) {
			continue // BOTH timestamps must clear the age gate
		}
		if !afterOrphanCursor(file, after) {
			continue // already covered by an earlier page of this scan
		}
		v := *file
		v.Links = slices.Clone(links)
		shortlist = append(shortlist, &v)
	}
	r.lock.RUnlock()

	// (created_at, id) ascending — the same total order the postgres keyset
	// query produces, so a cursor handed back by one backend means the same
	// thing in the other.
	sort.SliceStable(shortlist, func(i, j int) bool {
		return lessOrphanKeyset(shortlist[i], shortlist[j])
	})

	comReg := r.commodityFactory.CreateServiceRegistry()
	areaReg := r.areaFactory.CreateServiceRegistry()
	locReg := r.locationFactory.CreateServiceRegistry()

	probe := func(link models.FileLink) error {
		var err error
		switch link.EntityType {
		case models.FileLinkCommodity:
			// A trashed item still exists: it can be restored with its files.
			if _, err = comReg.Get(ctx, link.EntityID); errors.Is(err, registry.ErrNotFound) {
				_, err = comReg.GetTrashed(ctx, link.EntityID)
			}
		case models.FileLinkArea:
			_, err = areaReg.Get(ctx, link.EntityID)
		case models.FileLinkLocation:
			_, err = locReg.Get(ctx, link.EntityID)
		}
		return err
	}

	var orphans []*models.FileEntity
	for _, file := range shortlist {
		gone, err := allLinkTargetsGone(file.Links, probe)
		if err != nil {
			return nil, err
		}
		if !gone {
			continue
		}
		orphans = append(orphans, file)
		if len(orphans) >= limit {
			break
		}
	}
	return orphans, nil
}

// allLinkTargetsGone reports whether every link points at an entity the probe
// cannot find. A probe error other than ErrNotFound is returned: a transient
// failure must never read as "gone".
func allLinkTargetsGone(links []models.FileLink, probe func(models.FileLink) error) (bool, error) {
	for _, link := range links {
		err := probe(link)
		switch {
		case err == nil:
			return false, nil // the entity is alive — the file is not an orphan
		case errors.Is(err, registry.ErrNotFound):
		default:
			return false, errxtrace.Wrap("failed to probe linked entity existence", err)
		}
	}
	return true, nil
}

// orphanShapeEligible reports whether a file's links make it a candidate at
// all: at least one link, every link of an allowlisted type, with an entity
// id, and older than the cutoff.
func orphanShapeEligible(links []models.FileLink, olderThan time.Time) bool {
	if len(links) == 0 {
		return false
	}
	for _, l := range links {
		if !orphanCandidateLinkTypes[l.EntityType] || l.EntityID == "" || !l.CreatedAt.Before(olderThan) {
			return false
		}
	}
	return true
}

// lessOrphanKeyset orders two candidates by the (created_at, id) keyset the
// paged scan resumes on.
func lessOrphanKeyset(a, b *models.FileEntity) bool {
	if a.CreatedAt.Equal(b.CreatedAt) {
		return a.ID < b.ID
	}
	return a.CreatedAt.Before(b.CreatedAt)
}

// afterOrphanCursor reports whether file sorts strictly after the cursor in the
// (created_at, id) keyset order. A zero cursor accepts every row.
func afterOrphanCursor(file *models.FileEntity, after registry.OrphanCandidateCursor) bool {
	if after.IsZero() {
		return true
	}
	if file.CreatedAt.Equal(after.CreatedAt) {
		return file.ID > after.ID
	}
	return file.CreatedAt.After(after.CreatedAt)
}

// ListIDsByOriginalPath mirrors the postgres method — the ids of every file
// row, across EVERY tenant and group, that references the given blob key
// (#2241). Service-mode only: it reads the shared item map directly rather than
// through the visibility filter, because the whole point is to see the rows the
// caller cannot.
func (r *FileRegistry) ListIDsByOriginalPath(_ context.Context, originalPath string) ([]string, error) {
	if originalPath == "" {
		return nil, nil
	}
	var ids []string
	r.lock.RLock()
	defer r.lock.RUnlock()
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		file := pair.Value
		if file == nil || file.File == nil {
			continue
		}
		if file.OriginalPath == originalPath {
			ids = append(ids, file.ID)
		}
	}
	return ids, nil
}

// ExistingIDs mirrors the postgres method — the subset of ids that still have a
// file row (#2237). Service-mode only.
func (r *FileRegistry) ExistingIDs(_ context.Context, ids []string) ([]string, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	want := make(map[string]bool, len(ids))
	for _, id := range ids {
		want[id] = true
	}

	var existing []string
	r.lock.RLock()
	defer r.lock.RUnlock()
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		file := pair.Value
		if file == nil || !want[file.ID] {
			continue
		}
		existing = append(existing, file.ID)
	}
	return existing, nil
}

// SumSizeBreakdown mirrors the postgres aggregator: per-category byte
// totals with export bundles split out of "other" and trashed files counted
// in Trash. Every file counts once, however many links it has. The shared
// file map is already group-scoped via the user registry's groupID, so this
// iterates the group's files only.
func (r *FileRegistry) SumSizeBreakdown(_ context.Context) (registry.StorageBreakdown, error) {
	return sumSizeBreakdown(r.attachLinks(r.listAll())), nil
}

// sumSizeBreakdown places each file's bytes into its bucket.
func sumSizeBreakdown(files []*models.FileEntity) registry.StorageBreakdown {
	var breakdown registry.StorageBreakdown
	for _, file := range files {
		if file.File == nil {
			continue
		}
		size := file.SizeBytes
		if file.IsTrashed() {
			breakdown.Trash += size
			continue
		}
		if file.IsExportOwned() {
			breakdown.Exports += size
			continue
		}
		switch file.Category {
		case models.FileCategoryImages:
			breakdown.Images += size
		case models.FileCategoryDocuments:
			breakdown.Documents += size
		default:
			breakdown.Other += size
		}
	}
	return breakdown
}

// SumSizeBreakdownByGroup mirrors SumSizeBreakdown but for an explicit
// (tenant_id, group_id) tuple — see the interface doc. Iterates the
// shared file map filtered by the tuple so the worker can compute
// per-group usage without instantiating a request-scoped registry.
func (r *FileRegistry) SumSizeBreakdownByGroup(ctx context.Context, tenantID, groupID string) (registry.StorageBreakdown, error) {
	files, err := r.ListByGroup(ctx, tenantID, groupID)
	if err != nil {
		return registry.StorageBreakdown{}, err
	}
	return sumSizeBreakdown(files), nil
}

// ListByLinkedEntity returns files linked to a specific entity
func (r *FileRegistry) ListByLinkedEntity(ctx context.Context, entityType, entityID string) ([]*models.FileEntity, error) {
	allFiles, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	var filtered []*models.FileEntity
	for _, file := range allFiles {
		if file.LinkTo(entityType, entityID) != nil {
			filtered = append(filtered, file)
		}
	}
	sortFilesNewestFirst(filtered)

	return filtered, nil
}

// CountLinkedTo returns how many live files are linked to each entity.
func (r *FileRegistry) CountLinkedTo(ctx context.Context, entityType string, entityIDs []string) (map[string]int, error) {
	out := make(map[string]int, len(entityIDs))
	if len(entityIDs) == 0 {
		return out, nil
	}
	allFiles, err := r.List(ctx)
	if err != nil {
		return nil, err
	}
	for _, file := range allFiles {
		for _, id := range entityIDs {
			if file.LinkTo(entityType, id) != nil {
				out[id]++
			}
		}
	}
	return out, nil
}

// ListByGroup returns every file belonging to the given (tenant_id, group_id)
// tuple, trashed files included, bypassing the registry's user/group
// filtering. Mirrors the postgres counterpart used by GroupPurgeService to
// avoid a full file-table scan.
func (r *FileRegistry) ListByGroup(_ context.Context, tenantID, groupID string) ([]*models.FileEntity, error) {
	r.lock.RLock()
	var filtered []*models.FileEntity
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		file := pair.Value
		if file.TenantID == tenantID && file.GroupID == groupID {
			v := *file
			filtered = append(filtered, &v)
		}
	}
	r.lock.RUnlock()
	return r.attachLinks(filtered), nil
}

// ListByTenant returns every file of the tenant, trashed files included.
func (r *FileRegistry) ListByTenant(_ context.Context, tenantID string) ([]*models.FileEntity, error) {
	if tenantID == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "TenantID"))
	}
	r.lock.RLock()
	var filtered []*models.FileEntity
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		file := pair.Value
		if file.TenantID == tenantID {
			v := *file
			filtered = append(filtered, &v)
		}
	}
	r.lock.RUnlock()
	return r.attachLinks(filtered), nil
}

// ListByLinkedEntityAndMeta returns files linked to a specific entity with specific metadata
func (r *FileRegistry) ListByLinkedEntityAndMeta(ctx context.Context, entityType, entityID, entityMeta string) ([]*models.FileEntity, error) {
	allFiles, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	var filtered []*models.FileEntity
	for _, file := range allFiles {
		if l := file.LinkTo(entityType, entityID); l != nil && l.Meta == entityMeta {
			filtered = append(filtered, file)
		}
	}
	sortFilesNewestFirst(filtered)

	return filtered, nil
}

// GetMany returns the live files among ids, with their links.
func (r *FileRegistry) GetMany(ctx context.Context, ids []string) ([]*models.FileEntity, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	seen := make(map[string]bool, len(ids))
	var files []*models.FileEntity
	for _, id := range ids {
		if seen[id] {
			continue
		}
		seen[id] = true
		file, err := r.Get(ctx, id)
		if errors.Is(err, registry.ErrNotFound) {
			continue
		}
		if err != nil {
			return nil, err
		}
		files = append(files, file)
	}
	return files, nil
}

// FirstPhotos returns the oldest photo of each item among commodityIDs that
// is not in Trash.
func (r *FileRegistry) FirstPhotos(ctx context.Context, commodityIDs []string) (map[string]*models.FileEntity, error) {
	out := make(map[string]*models.FileEntity, len(commodityIDs))
	if len(commodityIDs) == 0 {
		return out, nil
	}
	wanted := make(map[string]bool, len(commodityIDs))
	for _, id := range commodityIDs {
		wanted[id] = !r.itemInTrash(id)
	}
	files, err := r.List(ctx)
	if err != nil {
		return nil, err
	}
	for _, f := range files {
		if f.Type != models.FileTypeImage || f.Category != models.FileCategoryImages {
			continue
		}
		for _, l := range f.Links {
			if l.EntityType != models.FileLinkCommodity || l.Meta != models.FileLinkMetaImages || !wanted[l.EntityID] {
				continue
			}
			cur := out[l.EntityID]
			if cur == nil || f.CreatedAt.Before(cur.CreatedAt) || (f.CreatedAt.Equal(cur.CreatedAt) && f.ID < cur.ID) {
				out[l.EntityID] = f
			}
		}
	}
	return out, nil
}

// CommodityIDsWithPhotos returns the items of the group that have a photo
// in the sense of FirstPhotos.
func (r *FileRegistry) CommodityIDsWithPhotos(ctx context.Context) ([]string, error) {
	files, err := r.List(ctx)
	if err != nil {
		return nil, err
	}
	seen := make(map[string]bool)
	var ids []string
	for _, f := range files {
		if f.Type != models.FileTypeImage || f.Category != models.FileCategoryImages {
			continue
		}
		for _, l := range f.Links {
			if l.EntityType != models.FileLinkCommodity || l.Meta != models.FileLinkMetaImages || seen[l.EntityID] {
				continue
			}
			seen[l.EntityID] = true
			ids = append(ids, l.EntityID)
		}
	}
	return ids, nil
}

// itemInTrash reports whether the item with this id is in Trash.
func (r *FileRegistry) itemInTrash(id string) bool {
	if r.commodityFactory == nil {
		return false
	}
	base := r.commodityFactory.baseCommodityRegistry
	base.lock.RLock()
	defer base.lock.RUnlock()
	c, ok := base.items.Get(id)
	return ok && c != nil && c.IsTrashed()
}

// Enhanced methods with simplified in-memory implementations

// FullTextSearch performs simple text search on files (simplified)
func (r *FileRegistry) FullTextSearch(ctx context.Context, query string, fileType *models.FileType, options ...registry.SearchOption) ([]*models.FileEntity, error) {
	// Use the existing search method as a simplified implementation
	files, err := r.Search(ctx, query, fileType, nil, nil, nil, nil)
	if err != nil {
		return nil, err
	}

	// Apply options
	opts := &registry.SearchOptions{Limit: len(files)}
	for _, opt := range options {
		opt(opts)
	}

	if opts.Offset > 0 && opts.Offset < len(files) {
		files = files[opts.Offset:]
	}
	if opts.Limit > 0 && opts.Limit < len(files) {
		files = files[:opts.Limit]
	}

	return files, nil
}

// FindByMimeType finds files by MIME types (simplified)
func (r *FileRegistry) FindByMimeType(ctx context.Context, mimeTypes []string) ([]*models.FileEntity, error) {
	allFiles, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	var filtered []*models.FileEntity
	for _, file := range allFiles {
		if slices.Contains(mimeTypes, file.MIMEType) {
			filtered = append(filtered, file)
		}
	}

	return filtered, nil
}

// FindByDateRange finds files within a date range (simplified)
func (r *FileRegistry) FindByDateRange(ctx context.Context, startDate, endDate string) ([]*models.FileEntity, error) {
	allFiles, err := r.List(ctx)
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

	var filtered []*models.FileEntity
	for _, file := range allFiles {
		if !file.CreatedAt.IsZero() {
			if (file.CreatedAt.Equal(start) || file.CreatedAt.After(start)) &&
				(file.CreatedAt.Equal(end) || file.CreatedAt.Before(end)) {
				filtered = append(filtered, file)
			}
		}
	}

	return filtered, nil
}

// FindLargeFiles finds files larger than the specified size (simplified)
func (r *FileRegistry) FindLargeFiles(ctx context.Context, minSizeBytes int64) ([]*models.FileEntity, error) {
	// Note: File size is not currently tracked in the FileEntity model
	// This is a placeholder implementation that returns empty results
	// In a full implementation, you would add a size field to the files table
	return []*models.FileEntity{}, nil
}
