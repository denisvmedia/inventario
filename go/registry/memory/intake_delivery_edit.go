package memory

import (
	"context"
	"errors"
	"slices"
	"time"

	"github.com/google/uuid"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

func (r *IntakeDocumentRegistry) PrepareDelivery(
	ctx context.Context, id string, prepare registry.IntakeDeliveryPreparation,
) (*registry.IntakeDeliveryWrite, error) {
	if err := r.requireGroup(); err != nil {
		return nil, err
	}
	if r.factory.intake == nil {
		return nil, registry.ErrNotFound
	}
	intake, err := r.factory.intake.createUserRegistry(ctx)
	if err != nil {
		return nil, err
	}
	files, err := intake.factory.fileFactory.createUserFileRegistry(ctx)
	if err != nil {
		return nil, err
	}

	if prepare.File != nil && len(prepare.File.Tags) != 0 {
		tagAtomicMu.Lock()
		defer tagAtomicMu.Unlock()
	}
	r.factory.writes.Lock()
	defer r.factory.writes.Unlock()
	r.lock.Lock()
	defer r.lock.Unlock()
	current, ok := r.items.Get(id)
	if !ok || current.GroupID != r.groupID {
		return nil, intakeDocumentNotFound(id)
	}
	if !prepare.Matches(current) {
		return nil, registry.ErrRevisionConflict
	}
	state := intake.factory.state
	state.mu.Lock()
	defer state.mu.Unlock()
	clientKey := models.IntakeDeliverySessionKeyPrefix + id
	if err := intake.checkDeliverySessionKey(ctx, clientKey, current); err != nil {
		return nil, err
	}
	if prepare.ScanQueueLimit > 0 && intake.countQueued() >= prepare.ScanQueueLimit {
		return nil, registry.ErrIntakeQueueFull
	}

	files.lock.Lock()
	defer files.lock.Unlock()
	var file *models.FileEntity
	if prepare.File == nil && current.FileID != nil {
		file, ok = files.items.Get(*current.FileID)
		if !ok || !files.isItemVisible(file) || file.IsTrashed() {
			return nil, registry.ErrNotFound
		}
	}
	out, err := r.publishDeliverySession(ctx, intake, clientKey, current, prepare, files, file)
	if err != nil {
		return nil, err
	}
	r.items.Set(id, out.Document)
	out.Document = new(*out.Document)
	return out, nil
}

func (r *IntakeRegistry) checkDeliverySessionKey(ctx context.Context, key string, doc *models.IntakeDocument) error {
	if _, err := r.GetSessionByClientKey(ctx, key); !errors.Is(err, registry.ErrNotFound) {
		if err == nil {
			return registry.ErrAlreadyExists
		}
		return err
	}
	for _, source := range r.factory.state.sources {
		if source.GroupID == r.groupID && source.ExternalSystem == doc.ExternalSystem &&
			source.ExternalInstance == doc.ExternalInstance && source.ExternalDocumentID == doc.ExternalDocumentID {
			return registry.ErrAlreadyExists
		}
	}
	return nil
}

func (r *IntakeDocumentRegistry) publishDeliverySession(
	ctx context.Context, intake *IntakeRegistry, clientKey string, current *models.IntakeDocument,
	prepare registry.IntakeDeliveryPreparation, files *FileRegistry, file *models.FileEntity,
) (*registry.IntakeDeliveryWrite, error) {
	now := time.Now().UTC()
	source := &models.IntakeSource{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
			EntityID: models.EntityID{ID: uuid.NewString(), UUID: uuid.NewString()},
			TenantID: intake.tenantID, GroupID: intake.groupID, CreatedByUserID: intake.userID,
		},
		ExternalSystem: current.ExternalSystem, ExternalInstance: current.ExternalInstance,
		ExternalDocumentID: current.ExternalDocumentID, OneItem: true,
		Status: models.IntakeSourceScanned, ScannedAt: &now, NextAttemptAt: now,
		CreatedAt: now, UpdatedAt: now,
	}
	// Copy the candidate before publishing any rows. Invalid field values
	// leave the prior delivery and file completely unchanged.
	staged := intakeState{candidates: make(map[string]*models.IntakeCandidate)}
	scan := prepare.ScanQueueLimit > 0
	if scan {
		fields, err := cloneIntakeFields(prepare.Candidate.Fields)
		if err != nil {
			return nil, err
		}
		source.DeliveredFields = fields
		source.Status = models.IntakeSourcePending
		source.ScannedAt = nil
		source.OneItem = false
	} else if err := staged.storeCandidates(source, []models.IntakeCandidate{prepare.Candidate}, now); err != nil {
		return nil, err
	}
	var sourceName string
	if scan {
		sourceName = prepare.SourceName
		if sourceName == "" {
			sourceName = current.ExternalSystem
		}
	}
	session, err := intake.Registry.CreateWithUser(ctx, models.IntakeSession{
		ClientKey: clientKey, Origin: models.IntakeOriginExternal, SourceName: sourceName,
		CreatedAt: now, UpdatedAt: now,
	})
	if err != nil {
		return nil, err
	}
	state := intake.factory.state
	source.SessionID = session.ID
	state.sources[source.ID] = source
	for candidateID, candidate := range staged.candidates {
		candidate.SessionID = session.ID
		state.candidates[candidateID] = candidate
	}
	var uploaded *models.FileEntity
	if prepare.File != nil {
		uploaded = r.insertDeliveryFileLocked(files, current, prepare.File, now)
		file = uploaded
	}
	doc := new(*current)
	doc.PayloadHash = prepare.PayloadHash
	doc.SourceName = prepare.SourceName
	doc.SourceURL = prepare.SourceURL
	doc.SourceTitle = prepare.SourceTitle
	doc.SessionID = new(session.ID)
	doc.Scanned = scan
	doc.UpdatedAt = now
	if file != nil {
		files.addLinkLocked(file, models.FileLink{
			EntityType: models.FileLinkIntake, EntityID: source.ID,
			Meta: models.DefaultFileLinkMeta(models.FileLinkIntake, file.Category),
		})
		if current.FileID != nil && *current.FileID != file.ID {
			trashReplacedDeliveryFile(files, *current.FileID, now)
		}
		doc.FileID = new(file.ID)
		doc.FileMetadata = models.IntakeFileMetadata(file)
	}
	return &registry.IntakeDeliveryWrite{Document: doc, Session: session, File: copyDeliveryFile(uploaded)}, nil
}

func (r *IntakeDocumentRegistry) ReviseDelivery(ctx context.Context, id string, edit registry.IntakeDeliveryEdit) (*registry.IntakeDeliveryWrite, error) {
	if err := r.requireGroup(); err != nil {
		return nil, err
	}
	drafts := r.factory.drafts
	if drafts == nil {
		return nil, registry.ErrNotFound
	}
	values, err := cloneDraftValues(edit.Values)
	if err != nil {
		return nil, err
	}
	fields, err := cloneIntakeFields(edit.Candidate.Fields)
	if err != nil {
		return nil, err
	}
	files, err := drafts.fileFactory.createUserFileRegistry(ctx)
	if err != nil {
		return nil, err
	}

	// Promotion and RecordProgress use the same draft-before-document order.
	if edit.File != nil && len(edit.File.Tags) != 0 {
		tagAtomicMu.Lock()
		defer tagAtomicMu.Unlock()
	}
	drafts.writes.Lock()
	defer drafts.writes.Unlock()
	r.factory.writes.Lock()
	defer r.factory.writes.Unlock()
	r.lock.Lock()
	defer r.lock.Unlock()
	stored, ok := r.items.Get(id)
	if !ok || stored.GroupID != r.groupID {
		return nil, intakeDocumentNotFound(id)
	}
	if !edit.Matches(stored) {
		return nil, registry.ErrRevisionConflict
	}

	// Intake holds its state before reading draft values or linking files.
	state := r.factory.intake.state
	state.mu.Lock()
	defer state.mu.Unlock()
	drafts.base.lock.Lock()
	defer drafts.base.lock.Unlock()
	files.lock.Lock()
	defer files.lock.Unlock()
	draft, _ := drafts.base.items.Get(*stored.DraftID)
	if ignored := r.editableDelivery(files, stored, draft); ignored != "" {
		return &registry.IntakeDeliveryWrite{Document: new(*stored), IgnoredReason: ignored}, nil
	}

	now := time.Now().UTC()
	doc := new(*stored)
	if err := r.reviseDeliveryReference(ctx, drafts, doc, draft.ID, edit); err != nil {
		return nil, err
	}
	sourceID := deliverySourceID(state, doc)
	var uploaded *models.FileEntity
	if edit.File != nil {
		uploaded = r.reviseDeliveryFile(files, doc, draft.ID, sourceID, edit.File, now)
	}
	for id, candidate := range state.candidates {
		if sourceID != "" && candidate.SourceID == sourceID {
			next := new(*candidate)
			next.Fields = fields
			next.Selected = edit.Candidate.Selected
			next.AcceptedFields = slices.Clone(edit.Candidate.AcceptedFields)
			next.Quantity = edit.Candidate.Quantity
			next.UpdatedAt = now
			state.candidates[id] = next
		}
	}
	next := new(*draft)
	next.Values = values
	next.UpdatedAt = now
	next.Revision++
	drafts.base.items.Set(draft.ID, next)
	doc.PayloadHash = edit.PayloadHash
	doc.SourceName = edit.SourceName
	doc.SourceURL = edit.SourceURL
	doc.SourceTitle = edit.SourceTitle
	doc.ReferenceSynced = true
	doc.DraftRevision = new(next.Revision)
	doc.UpdatedAt = now
	r.items.Set(id, doc)
	return &registry.IntakeDeliveryWrite{Document: new(*doc), File: copyDeliveryFile(uploaded)}, nil
}

func (r *IntakeDocumentRegistry) reviseDeliveryFile(
	files *FileRegistry, doc *models.IntakeDocument, draftID, sourceID string, input *models.FileEntity, now time.Time,
) *models.FileEntity {
	if doc.FileID != nil {
		current, _ := files.items.Get(*doc.FileID)
		if current.File != nil && input.File != nil && input.SHA256 != "" && current.SHA256 == input.SHA256 {
			if slices.Equal(current.Tags, input.Tags) {
				return nil
			}
			shared := slices.ContainsFunc(files.links.byFile[current.ID], func(link models.FileLink) bool {
				return !deliveryOwnsFileLink(link, draftID, sourceID)
			})
			if !shared {
				r.retagDeliveryFile(files, doc, current, draftID, input.Tags, now)
				return nil
			}
		}
	}
	uploaded := r.insertDeliveryFileLocked(files, doc, input, now)
	replaceDeliveryFile(files, doc, draftID, sourceID, uploaded, now)
	return uploaded
}

func deliveryOwnsFileLink(link models.FileLink, draftID, sourceID string) bool {
	return link.EntityType == models.FileLinkDraft && link.EntityID == draftID ||
		link.EntityType == models.FileLinkIntake && link.EntityID == sourceID
}

func (r *IntakeDocumentRegistry) retagDeliveryFile(
	files *FileRegistry, doc *models.IntakeDocument, file *models.FileEntity, draftID string, tags models.StringSlice, now time.Time,
) {
	updated := new(*file)
	updated.Tags = slices.Clone(tags)
	updated.UpdatedAt = models.DBTime(now)
	if r.factory.tags != nil && len(tags) != 0 {
		r.insertDeliveryFileTags(updated, now)
	}
	for _, link := range files.links.byFile[file.ID] {
		if link.EntityType == models.FileLinkDraft && link.EntityID == draftID {
			doc.FileMetadata = models.IntakeDraftFileMetadata(models.IntakeFileMetadata(updated), link)
			break
		}
	}
	files.items.Set(file.ID, updated)
}

func (r *IntakeDocumentRegistry) editableDelivery(files *FileRegistry, doc *models.IntakeDocument, draft *models.CommodityDraft) models.IntakeDeliveryIgnoredReason {
	switch {
	case draft == nil || draft.GroupID != r.groupID:
		return models.IntakeDeliveryRemoved
	case draft.Status == models.CommodityDraftPromoted:
		return models.IntakeDeliveryItem
	case draft.Status != models.CommodityDraftOpen:
		return models.IntakeDeliveryRemoved
	case doc.DraftRevision == nil || draft.Revision != *doc.DraftRevision:
		return models.IntakeDeliveryDraftEdited
	}
	if !hasOriginalDeliveryAttachments(files, doc, draft.ID) {
		return models.IntakeDeliveryDraftEdited
	}
	return ""
}

func hasOriginalDeliveryAttachments(files *FileRegistry, doc *models.IntakeDocument, draftID string) bool {
	var file *models.FileEntity
	if doc.FileID != nil {
		var ok bool
		file, ok = files.items.Get(*doc.FileID)
		if !ok || !files.isItemVisible(file) || file.IsTrashed() {
			return false
		}
	} else if doc.FileMetadata != "" {
		return false
	}
	var links int
	for _, attached := range files.links.byFile {
		for _, link := range attached {
			if link.EntityType != models.FileLinkDraft || link.EntityID != draftID {
				continue
			}
			if file == nil || link.FileID != file.ID ||
				doc.FileMetadata != models.IntakeDraftFileMetadata(models.IntakeFileMetadata(file), link) {
				return false
			}
			links++
		}
	}
	return doc.FileID == nil || links == 1
}

func deliverySourceID(state *intakeState, doc *models.IntakeDocument) string {
	if doc.SessionID == nil {
		return ""
	}
	for id, src := range state.sources {
		if src.SessionID == *doc.SessionID && src.ExternalSystem == doc.ExternalSystem &&
			src.ExternalInstance == doc.ExternalInstance && src.ExternalDocumentID == doc.ExternalDocumentID {
			return id
		}
	}
	return ""
}

func replaceDeliveryFile(files *FileRegistry, doc *models.IntakeDocument, draftID, sourceID string, file *models.FileEntity, now time.Time) {
	link, _ := files.addLinkLocked(file, models.FileLink{
		EntityType: models.FileLinkDraft, EntityID: draftID,
		Meta: models.DefaultFileLinkMeta(models.FileLinkDraft, file.Category),
	})
	if sourceID != "" {
		files.addLinkLocked(file, models.FileLink{
			EntityType: models.FileLinkIntake, EntityID: sourceID,
			Meta: models.DefaultFileLinkMeta(models.FileLinkIntake, file.Category),
		})
	}
	if doc.FileID != nil {
		id := *doc.FileID
		remaining := slices.DeleteFunc(slices.Clone(files.links.byFile[id]), func(link models.FileLink) bool {
			return deliveryOwnsFileLink(link, draftID, sourceID)
		})
		files.links.byFile[id] = remaining
		trashReplacedDeliveryFile(files, id, now)
	}
	doc.FileID = new(file.ID)
	doc.FileMetadata = models.IntakeDraftFileMetadata(models.IntakeFileMetadata(file), link)
}

func trashReplacedDeliveryFile(files *FileRegistry, id string, now time.Time) {
	old, ok := files.items.Get(id)
	if !ok || !files.isItemVisible(old) || old.IsTrashed() || len(files.links.byFile[id]) != 0 {
		return
	}
	trashed := new(*old)
	trashed.DeletedAt = &now
	trashed.DeletedBy = new(files.userID)
	files.items.Set(id, trashed)
}

// insertDeliveryFileLocked publishes an accepted upload with the rows that
// own it. The caller holds the file lock and takes tagAtomicMu first when
// the upload carries a tag.
func (r *IntakeDocumentRegistry) insertDeliveryFileLocked(
	files *FileRegistry, doc *models.IntakeDocument, input *models.FileEntity, now time.Time,
) *models.FileEntity {
	file := copyOut(input)
	file.TenantGroupAwareEntityID = models.TenantGroupAwareEntityID{
		EntityID: models.EntityID{ID: uuid.NewString(), UUID: uuid.NewString()},
		TenantID: doc.TenantID, GroupID: doc.GroupID, CreatedByUserID: files.userID,
	}
	file.ClearTrashState()
	file.Links = nil
	if r.factory.tags != nil && len(file.Tags) != 0 {
		r.insertDeliveryFileTags(file, now)
	}
	files.items.Set(file.ID, file)
	return file
}

func (r *IntakeDocumentRegistry) insertDeliveryFileTags(file *models.FileEntity, now time.Time) {
	tags := r.factory.tags.base
	tags.lock.Lock()
	defer tags.lock.Unlock()
	for _, slug := range file.Tags {
		var exists bool
		for pair := tags.items.Oldest(); pair != nil; pair = pair.Next() {
			tag := pair.Value
			if tag.GroupID == file.GroupID && tag.Kind == models.TagKindFile && tag.Slug == slug {
				exists = true
				break
			}
		}
		if exists {
			continue
		}
		tag := &models.Tag{
			TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
				EntityID: models.EntityID{ID: uuid.NewString(), UUID: uuid.NewString()},
				TenantID: file.TenantID, GroupID: file.GroupID, CreatedByUserID: file.CreatedByUserID,
			},
			Kind: models.TagKindFile, Slug: slug, Label: slug, Color: models.DefaultTagColor,
			CreatedAt: now, UpdatedAt: now,
		}
		tags.items.Set(tag.ID, tag)
	}
}

func copyDeliveryFile(file *models.FileEntity) *models.FileEntity {
	if file == nil {
		return nil
	}
	return copyOut(file)
}
