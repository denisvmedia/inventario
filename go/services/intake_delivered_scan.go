package services

import (
	"context"
	"errors"
	"maps"
	"slices"
	"strings"

	"go.5x5.cz/inventario/internal/aivision"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// mergeDeliveredScanFields keeps the product names and details the scan
// found, with the sender's accepted values taking precedence where both
// have facts. The sender's title also makes an otherwise empty scan useful.
func mergeDeliveredScanFields(delivered models.IntakeFields, products []models.IntakeCandidate) []models.IntakeCandidate {
	if len(delivered) == 0 {
		return products
	}
	if len(products) == 0 {
		products = []models.IntakeCandidate{{Selected: true, Quantity: 1}}
	}
	if len(products) == 1 {
		if _, replacesPrice := delivered[aivision.FieldNameOriginalPrice]; !replacesPrice {
			discardMismatchedLinePrice(&products[0], scannedCurrency(delivered))
		}
		applyDeliveredScanFields(delivered, &products[0])
		return products
	}
	shared := maps.Clone(delivered)
	delete(shared, aivision.FieldNameOriginalPrice)
	delete(shared, aivision.FieldNameSerialNumber)
	delete(shared, aivision.FieldNameWarrantyExpiresAt)
	currency := scannedCurrency(shared)
	for i := range products {
		discardMismatchedLinePrice(&products[i], currency)
		applyDeliveredScanFields(shared, &products[i])
	}
	return products
}

func scannedDocumentState(
	ctx context.Context, set *registry.Set, doc *models.IntakeDocument,
) (models.IntakeDocumentState, error) {
	if doc.SessionID != nil {
		_, err := set.IntakeRegistry.Get(ctx, *doc.SessionID)
		if err == nil {
			return models.IntakeDocumentBatch, nil
		}
		if !errors.Is(err, registry.ErrNotFound) {
			return "", err
		}
	}
	for _, id := range doc.ScanCommodityIDs {
		_, err := set.CommodityRegistry.Get(ctx, id)
		if err == nil {
			return models.IntakeDocumentItem, nil
		}
		if !errors.Is(err, registry.ErrNotFound) {
			return "", err
		}
	}
	for _, id := range doc.ScanDraftIDs {
		draft, err := set.CommodityDraftRegistry.Get(ctx, id)
		if err == nil && draft.Status == models.CommodityDraftOpen {
			return models.IntakeDocumentDraft, nil
		}
		if err != nil && !errors.Is(err, registry.ErrNotFound) {
			return "", err
		}
	}
	return models.IntakeDocumentRemoved, nil
}

func discardMismatchedLinePrice(product *models.IntakeCandidate, currency models.Currency) {
	lineCurrency := scannedCurrency(product.Fields)
	if !currency.IsValid() || !lineCurrency.IsValid() || currency == lineCurrency {
		return
	}
	// A line amount read in a different currency cannot be carried
	// over under the sender's currency.
	delete(product.Fields, aivision.FieldNameOriginalPrice)
	product.AcceptedFields = slices.DeleteFunc(product.AcceptedFields, func(field string) bool {
		return field == aivision.FieldNameOriginalPrice
	})
}

func applyDeliveredScanFields(delivered models.IntakeFields, product *models.IntakeCandidate) {
	if product.Fields == nil {
		product.Fields = make(models.IntakeFields, len(delivered))
	}
	for _, field := range IntakeReviewFields {
		value, ok := delivered[field]
		if !ok {
			continue
		}
		if field == aivision.FieldNameName {
			if name, ok := product.Fields[field].Value.(string); ok && name != "" {
				continue
			}
		}
		product.Fields[field] = value
		if !slices.Contains(product.AcceptedFields, field) {
			product.AcceptedFields = append(product.AcceptedFields, field)
		}
	}
}

func scannedCurrency(fields models.IntakeFields) models.Currency {
	value, _ := fields[aivision.FieldNameOriginalPriceCurrency].Value.(string)
	return models.Currency(strings.ToUpper(strings.TrimSpace(value)))
}
