package apiserver

import (
	"context"
	"errors"
	"net/http"
	"strings"

	"github.com/jellydator/validation"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// validateCoverFile reports why the file cannot be the cover of the item
// entityID, or of the item a draft becomes when entityType is
// models.FileLinkDraft. It must exist, be attached to the entity among its
// photos and be an image: the checks the cover resolver applies on read.
//
// A broken rule is a validation.Error, which the caller puts on the field of
// its request. Registry errors are returned as they are, registry.ErrNotFound
// for a file the group does not have among them.
func validateCoverFile(ctx context.Context, fileReg registry.FileRegistry, entityType, entityID, fileID string) error {
	file, err := fileReg.Get(ctx, fileID)
	if err != nil {
		return err
	}
	if file == nil || file.File == nil {
		return registry.ErrNotFound
	}
	link := file.LinkTo(entityType, entityID)
	if link == nil {
		return coverRefusal("file is not attached to this " + entityType)
	}
	// A cover is one of the item's photos: the attachments in its images
	// bucket, which the No photo filter counts as well.
	if link.Meta != models.FileLinkMetaImages {
		return coverRefusal("file is not attached to this " + entityType + " as a photo")
	}
	// Both must hold: the type follows from the MIME type and drives the
	// thumbnails, the category is what the user filed the file under. A JPEG
	// filed as an invoice is no cover.
	if file.Type != models.FileTypeImage {
		return coverRefusal("file is not an image")
	}
	if file.Category != models.FileCategoryImages {
		return coverRefusal("file is not categorised as an image")
	}
	return nil
}

func coverRefusal(msg string) error {
	return validation.NewError("invalid", msg)
}

// validateItemCover applies the rule of validateCoverFile to the
// cover_file_id of an item in a request body and names that field in the
// refusal, for a file the group does not have too. No ID and an empty one
// both mean no cover.
func validateItemCover(ctx context.Context, fileReg registry.FileRegistry, coverID *string, entityType, entityID string) error {
	if coverID == nil || strings.TrimSpace(*coverID) == "" {
		return nil
	}
	err := validateCoverFile(ctx, fileReg, entityType, entityID, strings.TrimSpace(*coverID))
	if errors.Is(err, registry.ErrNotFound) {
		err = coverRefusal("no file with this ID in the group")
	}
	if refusal, ok := errors.AsType[validation.Error](err); ok {
		return asAttributesError(validation.Errors{"cover_file_id": refusal})
	}
	return err
}

// validateChangedCover checks the cover of a full save only when the save
// changes it. Clients send an item back as they read it, and the photo it
// names may have gone to Trash or to another category since; the item then
// shows its first photo and must stay editable. A save based on an older
// revision is not checked either: the registry refuses it with the revision
// conflict, which tells the client to read the item again.
func validateChangedCover(ctx context.Context, fileReg registry.FileRegistry, stored, update *models.Commodity) error {
	if update.Revision > 0 && update.Revision < stored.Revision {
		return nil
	}
	if update.CoverFileID != nil && stored.CoverFileID != nil && *update.CoverFileID == *stored.CoverFileID {
		return nil
	}
	return validateItemCover(ctx, fileReg, update.CoverFileID, models.FileLinkCommodity, stored.ID)
}

// renderItemCoverError answers a refused cover_file_id with 422 and a failed
// check through renderEntityError.
func renderItemCoverError(w http.ResponseWriter, r *http.Request, err error) {
	if _, ok := errors.AsType[validation.Errors](err); ok {
		unprocessableEntityError(w, r, err)
		return
	}
	renderEntityError(w, r, err)
}
