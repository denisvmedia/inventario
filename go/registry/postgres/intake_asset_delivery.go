package postgres

import (
	"context"
	"database/sql"
	"errors"
	"fmt"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

var errAssetDeliveryAlreadyRecorded = errors.New("asset delivery already recorded")

func (r *IntakeDocumentRegistry) DeliverToAsset(ctx context.Context, delivery registry.IntakeAssetDelivery) (*registry.IntakeDeliveryWrite, bool, error) {
	if err := r.requireGroup(); err != nil {
		return nil, false, err
	}
	if err := delivery.Document.ValidateFields(ctx); err != nil {
		return nil, false, err
	}
	if delivery.Reference != nil {
		if err := delivery.Reference.ValidateFields(ctx); err != nil {
			return nil, false, err
		}
	}
	var result registry.IntakeDeliveryWrite
	var applied bool
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		// Follow the catalog-lock order of uploads and delivery revisions.
		if err := r.ensureDeliveryFileTags(ctx, tx, delivery.File); err != nil {
			return err
		}
		itemID, err := r.lockAssetDeliveryItem(ctx, tx, delivery.AssetNumber)
		if err != nil {
			return err
		}
		delivery.Document.CommodityID = &itemID
		doc, created, err := r.createIntakeDocumentInTx(ctx, tx, delivery.Document)
		if err != nil {
			return err
		}
		result.Document = &doc
		if !created {
			return errAssetDeliveryAlreadyRecorded
		}
		result.File, err = r.attachAssetDeliveryFile(ctx, tx, &doc, itemID, delivery.File)
		if err != nil {
			return err
		}
		if err := r.attachAssetDeliveryReference(ctx, tx, itemID, delivery.Reference); err != nil {
			return err
		}
		applied = true
		return nil
	})
	if errors.Is(err, errAssetDeliveryAlreadyRecorded) {
		return &result, false, nil
	}
	if err != nil && !applied {
		return nil, false, errxtrace.Wrap("failed to attach the delivery to an asset", err)
	}
	return &result, applied, err
}

func (r *IntakeDocumentRegistry) lockAssetDeliveryItem(ctx context.Context, tx *sqlx.Tx, number int) (string, error) {
	var id string
	query := fmt.Sprintf(`SELECT id FROM %s WHERE group_id = $1 AND asset_number = $2 AND NOT draft AND %s FOR SHARE`,
		r.tableNames.Commodities(), liveRow)
	err := tx.GetContext(ctx, &id, query, r.groupID, number)
	if errors.Is(err, sql.ErrNoRows) {
		return "", registry.ErrDeliveryAssetNotFound
	}
	return id, err
}

func (r *IntakeDocumentRegistry) attachAssetDeliveryFile(
	ctx context.Context, tx *sqlx.Tx, doc *models.IntakeDocument, itemID string, input *models.FileEntity,
) (*models.FileEntity, error) {
	if input == nil {
		return nil, nil
	}
	file, err := r.insertDeliveryFile(ctx, tx, input)
	if err != nil {
		return nil, err
	}
	files := &FileRegistry{tableNames: r.tableNames}
	link := models.FileLink{
		EntityType: models.FileLinkCommodity, EntityID: itemID,
		Meta: models.DefaultFileLinkMeta(models.FileLinkCommodity, file.Category),
	}
	if _, _, err := files.insertLink(ctx, tx, file, link); err != nil {
		return nil, err
	}
	doc.FileID = &file.ID
	doc.FileMetadata = models.IntakeFileMetadata(file)
	query := fmt.Sprintf(`UPDATE %s SET file_id = $1, file_metadata = $2 WHERE id = $3`, r.tableNames.IntakeDocuments())
	if _, err := tx.ExecContext(ctx, query, doc.FileID, doc.FileMetadata, doc.ID); err != nil {
		return nil, err
	}
	return file, nil
}

func (r *IntakeDocumentRegistry) attachAssetDeliveryReference(
	ctx context.Context, tx *sqlx.Tx, itemID string, ref *models.DocumentReference,
) error {
	if ref == nil {
		return nil
	}
	refs := &DocumentReferenceRegistry{
		tableNames: r.tableNames, tenantID: r.tenantID, groupID: r.groupID, userID: r.createdByUserID,
	}
	_, _, err := refs.attachReferenceTargets(ctx, tx, models.DocumentReferenceEntityCommodity, []string{itemID}, *ref)
	return err
}
