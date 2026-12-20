//go:build !legacy_xml_backup

package export

import (
	"cmp"
	"slices"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/backup/restore/types"
)

func (b *inbBuilder) loadDocumentReferences() error {
	factory := b.svc.factorySet.DocumentReferenceRegistryFactory
	if factory == nil {
		return nil
	}
	reg, err := factory.CreateUserRegistry(b.ctx)
	if err != nil {
		return errxtrace.Wrap("failed to create document reference registry", err)
	}
	refs, err := reg.List(b.ctx)
	if err != nil {
		return errxtrace.Wrap("failed to list document references", err)
	}
	b.documentReferences = refs
	return nil
}

func (b *inbBuilder) planDocumentReferences(locations []plannedLocation, unassigned plannedUnassigned) ([]byte, error) {
	items := make(map[string]bool)
	for _, location := range locations {
		for _, item := range location.doc.Commodities {
			items[item.ID] = true
		}
	}
	for _, item := range unassigned.doc.Commodities {
		items[item.ID] = true
	}
	if len(items) == 0 && len(b.draftUUIDByDBID) == 0 {
		return nil, nil
	}
	var doc types.INBDocumentReferences
	for _, ref := range b.documentReferences {
		entry := types.INBDocumentReference{
			URL: ref.Reference.URL, Title: ref.Reference.Title,
			CreatedAt: ref.Reference.CreatedAt.UTC().Format(time.RFC3339Nano),
			UpdatedAt: ref.Reference.UpdatedAt.UTC().Format(time.RFC3339Nano),
		}
		for _, id := range ref.CommodityIDs {
			if item := b.commodityUUIDByDBID[id]; items[item] {
				entry.CommodityIDs = append(entry.CommodityIDs, item)
			}
		}
		for _, id := range ref.DraftIDs {
			// A promotion after the references were read may have put the item
			// in the archive. Otherwise retain the archived draft association.
			if item := b.commodityUUIDByDBID[b.promotedItemByDraft[id]]; items[item] {
				entry.CommodityIDs = append(entry.CommodityIDs, item)
			} else if draft := b.draftUUIDByDBID[id]; draft != "" {
				entry.DraftIDs = append(entry.DraftIDs, draft)
			}
		}
		if len(entry.CommodityIDs) != 0 || len(entry.DraftIDs) != 0 {
			slices.Sort(entry.CommodityIDs)
			entry.CommodityIDs = slices.Compact(entry.CommodityIDs)
			slices.Sort(entry.DraftIDs)
			doc.References = append(doc.References, entry)
		}
	}
	if len(doc.References) == 0 {
		return nil, nil
	}
	slices.SortFunc(doc.References, func(a, b types.INBDocumentReference) int { return cmp.Compare(a.URL, b.URL) })
	data, err := encodeJSONMember(types.INBDocumentReferencesMember, doc)
	if err != nil {
		return nil, err
	}
	if limit := jsonDocLimit(); int64(len(data)) > limit {
		return nil, errxtrace.Classify(ErrDocumentReferencesTooLarge,
			errx.Attrs("member", types.INBDocumentReferencesMember, "size", len(data), "max", limit))
	}
	return data, nil
}

var ErrDocumentReferencesTooLarge = errx.NewSentinel("document references archive member is too large")
