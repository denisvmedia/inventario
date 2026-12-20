package memory

import (
	"cmp"
	"context"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/google/uuid"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

type DocumentReferenceRegistryFactory struct {
	mu     sync.RWMutex
	rows   map[string]*documentReferenceRow
	items  *Registry[models.Commodity, *models.Commodity]
	drafts *CommodityDraftRegistryFactory
}

type documentLinkTarget struct {
	kind string
	id   string
}

type documentReferenceRow struct {
	reference models.DocumentReference
	links     map[documentLinkTarget]models.DocumentReferenceLink
}

func NewDocumentReferenceRegistryFactory(items *CommodityRegistryFactory) *DocumentReferenceRegistryFactory {
	return &DocumentReferenceRegistryFactory{
		rows: make(map[string]*documentReferenceRow), items: items.baseCommodityRegistry,
	}
}

func (f *DocumentReferenceRegistryFactory) CreateUserRegistry(ctx context.Context) (registry.DocumentReferenceRegistry, error) {
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, err
	}
	return &DocumentReferenceRegistry{
		factory: f, tenantID: user.TenantID, groupID: appctx.GroupIDFromContext(ctx), userID: user.ID,
	}, nil
}

func (f *DocumentReferenceRegistryFactory) CreateServiceRegistry() registry.DocumentReferenceRegistry {
	return &DocumentReferenceRegistry{factory: f, service: true}
}

type DocumentReferenceRegistry struct {
	factory  *DocumentReferenceRegistryFactory
	tenantID string
	groupID  string
	userID   string
	service  bool
}

func (r *DocumentReferenceRegistry) requireGroup() error {
	if r.groupID == "" || r.service {
		return errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "GroupID"))
	}
	return nil
}

func (r *DocumentReferenceRegistry) visible(row *documentReferenceRow) bool {
	return r.service || (r.groupID == row.reference.GroupID && r.tenantID == row.reference.TenantID)
}

func (r *DocumentReferenceRegistry) List(_ context.Context) ([]registry.LinkedDocumentReference, error) {
	return r.list(nil), nil
}

func (r *DocumentReferenceRegistry) ListByCommodities(_ context.Context, ids ...string) ([]registry.LinkedDocumentReference, error) {
	if err := r.requireGroup(); err != nil {
		return nil, err
	}
	if len(ids) == 0 {
		return []registry.LinkedDocumentReference{}, nil
	}
	return r.list(ids), nil
}

func (r *DocumentReferenceRegistry) list(commodityIDs []string) []registry.LinkedDocumentReference {
	r.factory.mu.RLock()
	defer r.factory.mu.RUnlock()
	out := []registry.LinkedDocumentReference{}
	for _, row := range r.factory.rows {
		if !r.visible(row) {
			continue
		}
		if len(commodityIDs) != 0 && !slices.ContainsFunc(commodityIDs, func(id string) bool {
			_, linked := row.links[documentLinkTarget{models.DocumentReferenceEntityCommodity, id}]
			return linked
		}) {
			continue
		}
		out = append(out, row.view())
	}
	slices.SortFunc(out, func(a, b registry.LinkedDocumentReference) int {
		if byTitle := cmp.Compare(a.Reference.Title, b.Reference.Title); byTitle != 0 {
			return byTitle
		}
		return cmp.Compare(a.Reference.ID, b.Reference.ID)
	})
	return out
}

func (row *documentReferenceRow) view() registry.LinkedDocumentReference {
	result := registry.LinkedDocumentReference{Reference: new(row.reference), CommodityIDs: []string{}}
	for target := range row.links {
		switch target.kind {
		case models.DocumentReferenceEntityCommodity:
			result.CommodityIDs = append(result.CommodityIDs, target.id)
		case models.DocumentReferenceEntityDraft:
			result.DraftIDs = append(result.DraftIDs, target.id)
		}
	}
	slices.Sort(result.CommodityIDs)
	slices.Sort(result.DraftIDs)
	return result
}

func (r *DocumentReferenceRegistry) Attach(
	ctx context.Context, commodityID string, ref models.DocumentReference,
) (registry.LinkedDocumentReference, bool, error) {
	return r.AttachAll(ctx, []string{commodityID}, ref)
}

func (r *DocumentReferenceRegistry) AttachAll(
	ctx context.Context, commodityIDs []string, ref models.DocumentReference,
) (registry.LinkedDocumentReference, bool, error) {
	if err := r.requireGroup(); err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	if err := ref.ValidateFields(ctx); err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	f := r.factory
	f.items.lock.RLock()
	defer f.items.lock.RUnlock()
	if err := r.checkReferenceItems(commodityIDs); err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	result, created := r.attachLocked(models.DocumentReferenceEntityCommodity, commodityIDs, ref)
	return result, created, nil
}

func (r *DocumentReferenceRegistry) AttachDraft(
	ctx context.Context, draftID string, ref models.DocumentReference,
) (registry.LinkedDocumentReference, bool, error) {
	if err := r.requireGroup(); err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	if err := ref.ValidateFields(ctx); err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	f := r.factory.drafts
	if f == nil {
		return registry.LinkedDocumentReference{}, false, registry.ErrNotFound
	}
	f.writes.Lock()
	defer f.writes.Unlock()
	drafts, err := f.CreateUserRegistry(ctx)
	if err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	draft, err := drafts.Get(ctx, draftID)
	if err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	if err := checkOpen(draft); err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	result, created := r.attachLocked(models.DocumentReferenceEntityDraft, []string{draftID}, ref)
	return result, created, nil
}

// attachLocked runs with the target locked against removal or promotion.
func (r *DocumentReferenceRegistry) attachLocked(kind string, ids []string, ref models.DocumentReference) (registry.LinkedDocumentReference, bool) {
	f := r.factory
	f.mu.Lock()
	defer f.mu.Unlock()
	return r.attachTargets(kind, ids, ref)
}

func (r *DocumentReferenceRegistry) attachTargets(kind string, ids []string, ref models.DocumentReference) (registry.LinkedDocumentReference, bool) {
	f := r.factory
	row := r.findByURL(ref.URL)
	created := row == nil
	if created {
		ref.TenantGroupAwareEntityID = r.newEntityID(ref.UUID)
		ref.URLKey = ref.IndexURL()
		ref.StampCreated(time.Now())
		row = &documentReferenceRow{reference: ref, links: make(map[documentLinkTarget]models.DocumentReferenceLink)}
		f.rows[ref.ID] = row
	}
	for _, id := range ids {
		target := documentLinkTarget{kind, id}
		if _, linked := row.links[target]; !linked {
			row.links[target] = models.DocumentReferenceLink{
				TenantGroupAwareEntityID: r.newEntityID(""),
				ReferenceID:              row.reference.ID, EntityType: kind,
				EntityID: id, CreatedAt: time.Now().UTC(),
			}
		}
	}
	return row.view(), created
}

func (r *DocumentReferenceRegistry) checkReferenceItems(commodityIDs []string) error {
	if len(commodityIDs) == 0 {
		return registry.ErrFieldRequired
	}
	for _, id := range commodityIDs {
		item, ok := r.factory.items.items.Get(id)
		if !ok || item.GroupID != r.groupID || item.TenantID != r.tenantID || item.IsTrashed() {
			return registry.ErrNotFound
		}
	}
	return nil
}

func (r *DocumentReferenceRegistry) findByURL(url string) *documentReferenceRow {
	for _, row := range r.factory.rows {
		if r.visible(row) && row.reference.URL == url {
			return row
		}
	}
	return nil
}

func (r *DocumentReferenceRegistry) FindByURL(_ context.Context, reference models.DocumentReference) (registry.LinkedDocumentReference, error) {
	if err := r.requireGroup(); err != nil {
		return registry.LinkedDocumentReference{}, err
	}
	r.factory.mu.RLock()
	defer r.factory.mu.RUnlock()
	row := r.findByURL(reference.URL)
	if row == nil {
		return registry.LinkedDocumentReference{}, registry.ErrNotFound
	}
	return row.view(), nil
}

func (r *DocumentReferenceRegistry) newEntityID(savedUUID string) models.TenantGroupAwareEntityID {
	if savedUUID == "" {
		savedUUID = uuid.NewString()
	}
	return models.TenantGroupAwareEntityID{
		EntityID: models.EntityID{ID: uuid.NewString(), UUID: savedUUID},
		TenantID: r.tenantID, GroupID: r.groupID, CreatedByUserID: r.userID,
	}
}

func (r *DocumentReferenceRegistry) Rename(ctx context.Context, id, title string) (registry.LinkedDocumentReference, error) {
	if err := r.requireGroup(); err != nil {
		return registry.LinkedDocumentReference{}, err
	}
	r.factory.mu.Lock()
	defer r.factory.mu.Unlock()
	row := r.factory.rows[id]
	if row == nil || !r.visible(row) {
		return registry.LinkedDocumentReference{}, registry.ErrNotFound
	}
	ref := row.reference
	ref.Title = strings.TrimSpace(title)
	if err := ref.ValidateFields(ctx); err != nil {
		return registry.LinkedDocumentReference{}, err
	}
	ref.StampUpdated(time.Now(), &row.reference)
	row.reference = ref
	return row.view(), nil
}

func (r *DocumentReferenceRegistry) Detach(_ context.Context, commodityID, referenceID string) error {
	return r.detach(documentLinkTarget{models.DocumentReferenceEntityCommodity, commodityID}, referenceID)
}

func (r *DocumentReferenceRegistry) DetachDraft(_ context.Context, draftID, referenceID string) error {
	return r.detach(documentLinkTarget{models.DocumentReferenceEntityDraft, draftID}, referenceID)
}

func (r *DocumentReferenceRegistry) detach(target documentLinkTarget, referenceID string) error {
	if err := r.requireGroup(); err != nil {
		return err
	}
	r.factory.mu.Lock()
	defer r.factory.mu.Unlock()
	row := r.factory.rows[referenceID]
	if row == nil || !r.visible(row) {
		return registry.ErrNotFound
	}
	if _, linked := row.links[target]; !linked {
		return registry.ErrNotFound
	}
	delete(row.links, target)
	if len(row.links) == 0 {
		delete(r.factory.rows, referenceID)
	}
	return nil
}

func (f *DocumentReferenceRegistryFactory) dropCommodity(commodityID string) {
	f.dropTarget(documentLinkTarget{models.DocumentReferenceEntityCommodity, commodityID})
}

func (f *DocumentReferenceRegistryFactory) dropTarget(target documentLinkTarget) {
	f.mu.Lock()
	defer f.mu.Unlock()
	for id, row := range f.rows {
		delete(row.links, target)
		if len(row.links) == 0 {
			delete(f.rows, id)
		}
	}
}

func (f *DocumentReferenceRegistryFactory) promoteDraftLinks(draftID, itemID string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	from := documentLinkTarget{models.DocumentReferenceEntityDraft, draftID}
	to := documentLinkTarget{models.DocumentReferenceEntityCommodity, itemID}
	for _, row := range f.rows {
		if link, ok := row.links[from]; ok {
			delete(row.links, from)
			link.EntityType = to.kind
			link.EntityID = to.id
			row.links[to] = link
		}
	}
}

func (f *DocumentReferenceRegistryFactory) dropScope(tenantID, groupID string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	for id, row := range f.rows {
		if row.reference.TenantID == tenantID && (groupID == "" || row.reference.GroupID == groupID) {
			delete(f.rows, id)
		}
	}
}

// referenceAuthors covers either references or their placement on items.
// Both kinds are group-owned and survive deletion of their author.
type referenceAuthors struct {
	factory *DocumentReferenceRegistryFactory
	links   bool
}

func documentReferenceAuthors(fs *registry.FactorySet, links bool) func(context.Context) ([]createdByEntry, error) {
	return func(_ context.Context) ([]createdByEntry, error) {
		factory, ok := fs.DocumentReferenceRegistryFactory.(*DocumentReferenceRegistryFactory)
		if !ok {
			return nil, nil
		}
		return (referenceAuthors{factory: factory, links: links}).entries(), nil
	}
}

func (s referenceAuthors) entries() []createdByEntry {
	s.factory.mu.RLock()
	defer s.factory.mu.RUnlock()
	var rows []createdByEntry
	for _, row := range s.factory.rows {
		if !s.links {
			ref := row.reference
			rows = append(rows, createdByEntry{tenantID: ref.TenantID, groupID: ref.GroupID, createdBy: ref.CreatedByUserID})
			continue
		}
		for _, link := range row.links {
			rows = append(rows, createdByEntry{tenantID: link.TenantID, groupID: link.GroupID, createdBy: link.CreatedByUserID})
		}
	}
	return rows
}

func (s referenceAuthors) groupsCreatedBy(tenantID, userID string) []string {
	var groups []string
	for _, row := range s.entries() {
		if row.tenantID == tenantID && row.createdBy == userID {
			groups = append(groups, row.groupID)
		}
	}
	slices.Sort(groups)
	return slices.Compact(groups)
}

func (s referenceAuthors) reattributeCreator(tenantID, userID string, heirs map[string]string) map[string]int {
	s.factory.mu.Lock()
	defer s.factory.mu.Unlock()
	moved := map[string]int{}
	for _, row := range s.factory.rows {
		heir := heirs[row.reference.GroupID]
		if row.reference.TenantID != tenantID || heir == "" {
			continue
		}
		if !s.links {
			if row.reference.CreatedByUserID == userID {
				row.reference.CreatedByUserID = heir
				moved[row.reference.GroupID]++
			}
			continue
		}
		for id, link := range row.links {
			if link.CreatedByUserID == userID {
				link.CreatedByUserID = heir
				row.links[id] = link
				moved[link.GroupID]++
			}
		}
	}
	return moved
}
