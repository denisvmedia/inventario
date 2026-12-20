package postgres

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"slices"
	"time"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres/store"
)

func (r *IntakeDocumentRegistry) PrepareDelivery(
	ctx context.Context, id string, prepare registry.IntakeDeliveryPreparation,
) (*registry.IntakeDeliveryWrite, error) {
	if err := r.requireGroup(); err != nil {
		return nil, err
	}
	var doc models.IntakeDocument
	var session models.IntakeSession
	var storedFile *models.FileEntity
	var prepared bool
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		if err := r.ensureDeliveryFileTags(ctx, tx, prepare.File); err != nil {
			return err
		}
		var err error
		storedFile, err = r.insertDeliveryFile(ctx, tx, prepare.File)
		if err != nil {
			return err
		}
		if err := r.lockDeliveryDocument(ctx, tx, id, &doc); err != nil {
			return err
		}
		if !prepare.Matches(&doc) {
			return registry.ErrRevisionConflict
		}
		fileID := doc.FileID
		if storedFile != nil {
			fileID = &storedFile.ID
		}
		var fileIDs []string
		if fileID != nil {
			fileIDs = []string{*fileID}
		}
		scan := prepare.ScanQueueLimit > 0
		if err := r.startDeliveredSession(ctx, tx, &doc, prepare, fileIDs, &session); err != nil {
			return err
		}
		var metadata string
		if fileID != nil {
			// insertSource took a share lock on the file after inserting
			// the session. A legacy creator takes them in the same order.
			files := &FileRegistry{tableNames: r.tableNames}
			file, err := files.lockFileForShare(ctx, tx, *fileID)
			if err != nil {
				return err
			}
			metadata = models.IntakeFileMetadata(file)
		}
		if err := r.trashReplacedPendingDeliveryFile(ctx, tx, doc.FileID, fileID, session.CreatedAt); err != nil {
			return err
		}
		update := fmt.Sprintf(`
			UPDATE %s SET payload_hash = $1, source_name = $2, source_url = $3, source_title = $4,
				session_id = $5, file_id = $6, file_metadata = $7, updated_at = $8, scanned = $9
			WHERE id = $10 AND group_id = $11 RETURNING %s`, r.tableNames.IntakeDocuments(), store.Columns[models.IntakeDocument]())
		err = tx.QueryRowxContext(ctx, update, prepare.PayloadHash, prepare.SourceName, prepare.SourceURL, prepare.SourceTitle,
			session.ID, fileID, metadata, session.CreatedAt, scan, id, r.groupID).StructScan(&doc)
		prepared = err == nil
		return err
	})
	if err != nil {
		if prepared {
			// A lost commit acknowledgment can leave the uploaded file
			// attached. Return its identity so the caller keeps the blob.
			return &registry.IntakeDeliveryWrite{Document: &doc, File: storedFile}, errxtrace.Wrap("failed to commit prepared delivery", err)
		}
		return nil, errxtrace.Wrap("failed to prepare delivered document", err)
	}
	return &registry.IntakeDeliveryWrite{Document: &doc, Session: &session, File: storedFile}, nil
}

func (r *IntakeDocumentRegistry) startDeliveredSession(
	ctx context.Context, tx *sqlx.Tx, doc *models.IntakeDocument, prepare registry.IntakeDeliveryPreparation,
	fileIDs []string, session *models.IntakeSession,
) error {
	intake := &IntakeRegistry{
		tableNames: r.tableNames, tenantID: r.tenantID, groupID: r.groupID, createdByUserID: r.createdByUserID,
	}
	scan := prepare.ScanQueueLimit > 0
	start := models.IntakeSession{
		ClientKey: models.IntakeDeliverySessionKeyPrefix + doc.ID,
		Origin:    models.IntakeOriginExternal,
	}
	input := registry.IntakeSourceInput{
		FileIDs: fileIDs, OneItem: !scan, ExternalSystem: doc.ExternalSystem,
		ExternalInstance: doc.ExternalInstance, ExternalDocumentID: doc.ExternalDocumentID,
		Delivered: &registry.IntakeScan{Candidates: []models.IntakeCandidate{prepare.Candidate}},
	}
	if scan {
		input.Delivered = nil
		input.DeliveredFields = prepare.Candidate.Fields
		start.SourceName = prepare.SourceName
		if start.SourceName == "" {
			start.SourceName = doc.ExternalSystem
		}
	}
	var created bool
	if err := intake.createSessionInTx(ctx, tx, start, []registry.IntakeSourceInput{input}, prepare.ScanQueueLimit, session, &created); err != nil {
		return err
	}
	if !created {
		return registry.ErrAlreadyExists
	}
	return nil
}

func (r *IntakeDocumentRegistry) trashReplacedPendingDeliveryFile(ctx context.Context, tx *sqlx.Tx, previous, next *string, now time.Time) error {
	if previous == nil || next == nil || *previous == *next {
		return nil
	}
	_, err := r.lockDeliveryFile(ctx, tx, *previous)
	if errors.Is(err, sql.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	return r.trashReplacedDeliveryFile(ctx, tx, *previous, now)
}

func (r *IntakeDocumentRegistry) ensureDeliveryFileTags(ctx context.Context, tx *sqlx.Tx, input *models.FileEntity) error {
	if input == nil {
		return nil
	}
	return ensureTagRowsInTx(ctx, tx, r.tableNames, r.tenantID, r.groupID, r.createdByUserID, models.TagKindFile, []string(input.Tags))
}

func (r *IntakeDocumentRegistry) insertDeliveryFile(ctx context.Context, tx *sqlx.Tx, input *models.FileEntity) (*models.FileEntity, error) {
	if input == nil {
		return nil, nil
	}
	file := new(*input)
	file.SetID(generateID())
	file.SetUUID(generateID())
	file.SetTenantID(r.tenantID)
	file.SetGroupID(r.groupID)
	file.SetCreatedByUserID(r.createdByUserID)
	if err := store.NewTxRegistry[models.FileEntity](tx, r.tableNames.Files()).Insert(ctx, file); err != nil {
		return nil, err
	}
	return file, nil
}

func (r *IntakeDocumentRegistry) lockDeliveryDocument(ctx context.Context, tx *sqlx.Tx, id string, doc *models.IntakeDocument) error {
	query := fmt.Sprintf(`SELECT %s FROM %s WHERE id = $1 AND group_id = $2 FOR UPDATE`,
		store.Columns[models.IntakeDocument](), r.tableNames.IntakeDocuments())
	err := tx.QueryRowxContext(ctx, query, id, r.groupID).StructScan(doc)
	if errors.Is(err, sql.ErrNoRows) {
		return intakeDocumentNotFound(id)
	}
	return err
}

var errIgnoredDelivery = errors.New("delivery update was ignored")

func (r *IntakeDocumentRegistry) ReviseDelivery(ctx context.Context, id string, edit registry.IntakeDeliveryEdit) (*registry.IntakeDeliveryWrite, error) {
	if err := r.requireGroup(); err != nil {
		return nil, err
	}
	initial, err := r.Get(ctx, id)
	if err != nil {
		return nil, err
	}
	if !edit.Matches(initial) {
		return nil, registry.ErrRevisionConflict
	}

	var doc models.IntakeDocument
	var ignored models.IntakeDeliveryIgnoredReason
	var applied bool
	var storedFile *models.FileEntity
	err = r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		// Match the tag-before-file lock order of other file writes.
		if err := r.ensureDeliveryFileTags(ctx, tx, edit.File); err != nil {
			return err
		}
		// Promotion and RecordProgress lock the draft before its document.
		drafts := &CommodityDraftRegistry{tableNames: r.tableNames, groupID: r.groupID}
		draft, err := drafts.lockDraft(ctx, tx, *initial.DraftID)
		if err != nil && !errors.Is(err, registry.ErrNotFound) {
			return err
		}
		if err := r.lockDeliveryDocument(ctx, tx, id, &doc); err != nil {
			return err
		}
		if !edit.Matches(&doc) || *doc.DraftID != *initial.DraftID {
			return registry.ErrRevisionConflict
		}

		ignored, err = r.editableDelivery(ctx, tx, &doc, draft)
		if err != nil {
			return err
		}
		if ignored != "" {
			// Roll back any catalog tags staged for the upload.
			return errIgnoredDelivery
		}
		now := time.Now().UTC()
		sourceID, err := r.updateDeliveryCandidate(ctx, tx, &doc, edit.Candidate, now)
		if err != nil {
			return err
		}
		storedFile, err = r.reviseDeliveryFile(ctx, tx, &doc, draft.ID, sourceID, edit.File, now)
		if err != nil {
			return err
		}
		err = r.editDelivery(ctx, tx, &doc, *draft, edit, now)
		applied = err == nil
		return err
	})
	if errors.Is(err, errIgnoredDelivery) {
		return &registry.IntakeDeliveryWrite{Document: &doc, IgnoredReason: ignored}, nil
	}
	if err != nil {
		if applied {
			return &registry.IntakeDeliveryWrite{Document: &doc, File: storedFile}, errxtrace.Wrap("failed to commit delivery revision", err)
		}
		return nil, errxtrace.Wrap("failed to revise delivered document", err)
	}
	return &registry.IntakeDeliveryWrite{Document: &doc, File: storedFile}, nil
}

func (r *IntakeDocumentRegistry) editableDelivery(ctx context.Context, tx *sqlx.Tx, doc *models.IntakeDocument, draft *models.CommodityDraft) (models.IntakeDeliveryIgnoredReason, error) {
	switch {
	case draft != nil && draft.Status == models.CommodityDraftPromoted:
		return models.IntakeDeliveryItem, nil
	case draft == nil || draft.Status != models.CommodityDraftOpen:
		return models.IntakeDeliveryRemoved, nil
	case doc.DraftRevision == nil || draft.Revision != *doc.DraftRevision:
		return models.IntakeDeliveryDraftEdited, nil
	}
	var file *models.FileEntity
	if doc.FileID != nil {
		var err error
		file, err = r.lockDeliveryFile(ctx, tx, *doc.FileID)
		if errors.Is(err, sql.ErrNoRows) {
			return models.IntakeDeliveryDraftEdited, nil
		}
		if err != nil {
			return "", err
		}
		if file.IsTrashed() {
			return models.IntakeDeliveryDraftEdited, nil
		}
	} else if doc.FileMetadata != "" {
		return models.IntakeDeliveryDraftEdited, nil
	}
	// Detach removes link rows directly. Lock the observed links so a
	// member cannot detach between this check and the replacement.
	query := fmt.Sprintf(`SELECT %s FROM %s WHERE entity_type = $1 AND entity_id = $2 FOR UPDATE`,
		store.Columns[models.FileLink](), r.tableNames.FileLinks())
	var links []models.FileLink
	if err := tx.SelectContext(ctx, &links, query, models.FileLinkDraft, draft.ID); err != nil {
		return "", err
	}
	if file == nil && len(links) == 0 {
		return "", nil
	}
	if file != nil && len(links) == 1 && links[0].FileID == file.ID &&
		doc.FileMetadata == models.IntakeDraftFileMetadata(models.IntakeFileMetadata(file), links[0]) {
		return "", nil
	}
	return models.IntakeDeliveryDraftEdited, nil
}

func (r *IntakeDocumentRegistry) lockDeliveryFile(ctx context.Context, tx *sqlx.Tx, id string) (*models.FileEntity, error) {
	var file models.FileEntity
	query := fmt.Sprintf(`SELECT %s FROM %s WHERE id = $1 FOR UPDATE`, store.Columns[models.FileEntity](), r.tableNames.Files())
	if err := tx.QueryRowxContext(ctx, query, id).StructScan(&file); err != nil {
		return nil, err
	}
	return &file, nil
}

func (r *IntakeDocumentRegistry) editDelivery(
	ctx context.Context, tx *sqlx.Tx, doc *models.IntakeDocument, draft models.CommodityDraft,
	edit registry.IntakeDeliveryEdit, now time.Time,
) error {
	if err := r.reviseDeliveryReference(ctx, tx, doc, draft.ID, edit); err != nil {
		return err
	}
	updateDraft := fmt.Sprintf(`
		UPDATE %s SET form_values = $1, revision = revision + 1, updated_at = $2
		WHERE id = $3 AND revision = $4 RETURNING revision`, r.tableNames.CommodityDrafts())
	var revision int
	if err := tx.QueryRowxContext(ctx, updateDraft, edit.Values, now, draft.ID, draft.Revision).Scan(&revision); err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return registry.ErrRevisionConflict
		}
		return err
	}
	updateDoc := fmt.Sprintf(`
		UPDATE %s SET payload_hash = $1, source_name = $2, source_url = $3, draft_revision = $4,
			file_id = $5, file_metadata = $6, updated_at = $7, source_title = $8, reference_synced = true
		WHERE id = $9 AND group_id = $10 AND payload_hash = $11 RETURNING %s`,
		r.tableNames.IntakeDocuments(), store.Columns[models.IntakeDocument]())
	err := tx.QueryRowxContext(ctx, updateDoc, edit.PayloadHash, edit.SourceName, edit.SourceURL, revision,
		doc.FileID, doc.FileMetadata, now, edit.SourceTitle, doc.ID, r.groupID, edit.ExpectedHash).StructScan(doc)
	if errors.Is(err, sql.ErrNoRows) {
		return registry.ErrRevisionConflict
	}
	return err
}

func (r *IntakeDocumentRegistry) reviseDeliveryFile(
	ctx context.Context, tx *sqlx.Tx, doc *models.IntakeDocument, draftID, sourceID string, input *models.FileEntity, now time.Time,
) (*models.FileEntity, error) {
	if input == nil {
		return nil, nil
	}
	keep, err := r.retainDeliveryFile(ctx, tx, doc, draftID, sourceID, input, now)
	if keep || err != nil {
		return nil, err
	}
	file, err := r.insertDeliveryFile(ctx, tx, input)
	if err != nil {
		return nil, err
	}
	if err := r.replaceDeliveryFile(ctx, tx, doc, draftID, sourceID, file, now); err != nil {
		return nil, err
	}
	return file, nil
}

func (r *IntakeDocumentRegistry) retainDeliveryFile(
	ctx context.Context, tx *sqlx.Tx, doc *models.IntakeDocument, draftID, sourceID string, input *models.FileEntity, now time.Time,
) (bool, error) {
	if doc.FileID == nil || input.File == nil || input.SHA256 == "" {
		return false, nil
	}
	current, err := r.lockDeliveryFile(ctx, tx, *doc.FileID)
	if err != nil {
		return false, err
	}
	if current.File == nil || current.SHA256 != input.SHA256 {
		return false, nil
	}
	if slices.Equal(current.Tags, input.Tags) {
		return true, nil
	}
	shared, err := r.deliveryFileIsShared(ctx, tx, current.ID, draftID, sourceID)
	if shared || err != nil {
		return false, err
	}
	return true, r.retagDeliveryFile(ctx, tx, doc, draftID, input.Tags, now)
}

func (r *IntakeDocumentRegistry) deliveryFileIsShared(
	ctx context.Context, tx *sqlx.Tx, fileID, draftID, sourceID string,
) (bool, error) {
	// Attaching a link takes a share lock on the same file row.
	query := fmt.Sprintf(`SELECT EXISTS (SELECT 1 FROM %s WHERE file_id = $1
		AND NOT ((entity_type = $2 AND entity_id = $3) OR (entity_type = $4 AND entity_id = $5)))`, r.tableNames.FileLinks())
	var shared bool
	err := tx.GetContext(ctx, &shared, query, fileID, models.FileLinkDraft, draftID, models.FileLinkIntake, sourceID)
	return shared, err
}

func (r *IntakeDocumentRegistry) retagDeliveryFile(
	ctx context.Context, tx *sqlx.Tx, doc *models.IntakeDocument, draftID string, tags models.StringSlice, now time.Time,
) error {
	update := fmt.Sprintf(`UPDATE %s SET tags = $1, updated_at = $2 WHERE id = $3
		AND COALESCE(tags, '[]'::jsonb) IS DISTINCT FROM $1::jsonb RETURNING %s`,
		r.tableNames.Files(), store.Columns[models.FileEntity]())
	var file models.FileEntity
	err := tx.QueryRowxContext(ctx, update, tags, now, *doc.FileID).StructScan(&file)
	if errors.Is(err, sql.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	var link models.FileLink
	query := fmt.Sprintf(`SELECT %s FROM %s WHERE file_id = $1 AND entity_type = $2 AND entity_id = $3`,
		store.Columns[models.FileLink](), r.tableNames.FileLinks())
	if err := tx.GetContext(ctx, &link, query, file.ID, models.FileLinkDraft, draftID); err != nil {
		return err
	}
	doc.FileMetadata = models.IntakeDraftFileMetadata(models.IntakeFileMetadata(&file), link)
	return nil
}

func (r *IntakeDocumentRegistry) updateDeliveryCandidate(
	ctx context.Context, tx *sqlx.Tx, doc *models.IntakeDocument, cand models.IntakeCandidate, now time.Time,
) (string, error) {
	if doc.SessionID == nil {
		return "", nil
	}
	session := fmt.Sprintf(`SELECT id FROM %s WHERE id = $1 FOR SHARE`, r.tableNames.IntakeSessions())
	var sessionID string
	if err := tx.QueryRowxContext(ctx, session, *doc.SessionID).Scan(&sessionID); err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return "", nil
		}
		return "", err
	}
	var sourceID string
	source := fmt.Sprintf(`
		SELECT id FROM %s WHERE session_id = $1 AND external_system = $2 AND external_instance = $3 AND external_document_id = $4
		FOR SHARE`, r.tableNames.IntakeSources())
	err := tx.QueryRowxContext(ctx, source, sessionID, doc.ExternalSystem, doc.ExternalInstance, doc.ExternalDocumentID).Scan(&sourceID)
	if errors.Is(err, sql.ErrNoRows) {
		return "", nil // The session was removed.
	}
	if err != nil {
		return "", err
	}
	update := fmt.Sprintf(`
		UPDATE %s SET fields = $1, selected = $2, accepted_fields = $3, quantity = $4, updated_at = $5
		WHERE source_id = $6`, r.tableNames.IntakeCandidates())
	_, err = tx.ExecContext(ctx, update, cand.Fields, cand.Selected, cand.AcceptedFields, cand.Quantity, now, sourceID)
	return sourceID, err
}

func (r *IntakeDocumentRegistry) replaceDeliveryFile(
	ctx context.Context, tx *sqlx.Tx, doc *models.IntakeDocument, draftID, sourceID string, file *models.FileEntity, now time.Time,
) error {
	files := &FileRegistry{tableNames: r.tableNames, createdByUserID: r.createdByUserID}
	links := []models.FileLink{{EntityType: models.FileLinkDraft, EntityID: draftID}}
	if sourceID != "" {
		links = append(links, models.FileLink{EntityType: models.FileLinkIntake, EntityID: sourceID})
	}
	detach := fmt.Sprintf(`DELETE FROM %s WHERE file_id = $1 AND entity_type = $2 AND entity_id = $3`, r.tableNames.FileLinks())
	for _, link := range links {
		link.Meta = models.DefaultFileLinkMeta(link.EntityType, file.Category)
		stored, _, err := files.insertLink(ctx, tx, file, link)
		if err != nil {
			return err
		}
		if link.EntityType == models.FileLinkDraft {
			doc.FileMetadata = models.IntakeDraftFileMetadata(models.IntakeFileMetadata(file), *stored)
		}
		if doc.FileID != nil {
			if _, err := tx.ExecContext(ctx, detach, *doc.FileID, link.EntityType, link.EntityID); err != nil {
				return err
			}
		}
	}
	if doc.FileID != nil {
		if err := r.trashReplacedDeliveryFile(ctx, tx, *doc.FileID, now); err != nil {
			return err
		}
	}
	doc.FileID = &file.ID
	return nil
}

func (r *IntakeDocumentRegistry) trashReplacedDeliveryFile(ctx context.Context, tx *sqlx.Tx, id string, now time.Time) error {
	trash := fmt.Sprintf(`
		UPDATE %s SET deleted_at = $2, deleted_by = $3
		WHERE id = $1 AND deleted_at IS NULL AND NOT EXISTS (SELECT 1 FROM %s WHERE file_id = $1)`,
		r.tableNames.Files(), r.tableNames.FileLinks())
	_, err := tx.ExecContext(ctx, trash, id, now, r.createdByUserID)
	return err
}
