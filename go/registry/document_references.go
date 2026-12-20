package registry

import (
	"context"

	"go.5x5.cz/inventario/models"
)

// LinkedDocumentReference includes the IDs of all items sharing a reference.
type LinkedDocumentReference struct {
	Reference    *models.DocumentReference
	CommodityIDs []string
	DraftIDs     []string
}

// DocumentReferenceRegistry manages the group's document references and
// their item links. Attaching and detaching update both tables together.
type DocumentReferenceRegistry interface {
	List(ctx context.Context) ([]LinkedDocumentReference, error)
	ListByCommodities(ctx context.Context, ids ...string) ([]LinkedDocumentReference, error)
	FindByURL(ctx context.Context, reference models.DocumentReference) (LinkedDocumentReference, error)
	Attach(ctx context.Context, commodityID string, reference models.DocumentReference) (LinkedDocumentReference, bool, error)
	// AttachAll links one reference to the items in a single transaction.
	AttachAll(ctx context.Context, commodityIDs []string, reference models.DocumentReference) (LinkedDocumentReference, bool, error)
	AttachDraft(ctx context.Context, draftID string, reference models.DocumentReference) (LinkedDocumentReference, bool, error)
	Rename(ctx context.Context, id, title string) (LinkedDocumentReference, error)
	Detach(ctx context.Context, commodityID, referenceID string) error
	DetachDraft(ctx context.Context, draftID, referenceID string) error
}

type DocumentReferenceRegistryFactory interface {
	CreateUserRegistry(ctx context.Context) (DocumentReferenceRegistry, error)
	CreateServiceRegistry() DocumentReferenceRegistry
}
