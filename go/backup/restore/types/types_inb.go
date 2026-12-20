package types

import (
	"encoding/json"
	"path"
	"strconv"
	"strings"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/shopspring/decimal"

	"go.5x5.cz/inventario/models"
)

// This file mirrors the JSON document schemas the `.inb` exporter writes (see
// backup/export/inb_types.go) for the restore-side decode (issue #534). The two
// packages can't share a type (export must not depend on restore and vice
// versa), so the shapes are duplicated and MUST stay in sync.

// INBManifestMember is the inner-tar member name of the manifest document. Kept
// in sync with backup/export.INBManifestName.
const INBManifestMember = "manifest.json"

// INBUnassignedMember is the inner-tar member name of the area-less ("unassigned")
// commodities document (issue #1986). Kept in sync with
// backup/export.INBUnassignedName. Absent from archives with no unassigned items.
const INBUnassignedMember = "unassigned-commodities.json"

// INBFilesMember is the inner-tar member name of the non-commodity files document
// (issue #2235): location-/area-linked and standalone files. Kept in sync with
// backup/export.INBFilesName. Absent from 2.0 archives and from any archive that
// carries no such file, so it must be dispatched by name and never required.
//
// It lives under the `files/` prefix on purpose (see backup/export.INBFilesName),
// so the walker MUST match it before the generic `files/` byte-member case.
const INBFilesMember = "files/_index.json"

// INBDraftsMember is the inner-tar member name of the drafts document (format
// 3.5). Kept in sync with backup/export.INBDraftsName. It lives under the
// `files/` prefix too, so the walker matches it before the file-bytes case.
const INBDraftsMember = "files/_drafts.json"

// INBIntakeDocumentsMember is the inner-tar member name of the delivered
// documents (format 3.7). Kept in sync with
// backup/export.INBIntakeDocumentsName; also under `files/`.
const INBIntakeDocumentsMember = "files/_intake_documents.json"

// INBPricesKeepZero is the first format version (MAJOR, MINOR) whose archives
// write a known zero price as "0" and leave an unknown price out. Kept in sync
// with backup/export.INBFormatVersion.
var INBPricesKeepZero = [2]int{3, 1}

// PriceReading says how a restore reads an archive's prices.
type PriceReading int

const (
	// PricesKeepZero reads an archive at INBPricesKeepZero or later: an
	// absent price is unknown and "0" is a known zero.
	PricesKeepZero PriceReading = iota
	// PricesOmitZero reads an older archive, which left out every zero
	// price. See INBCommodity.ConvertToCommodity.
	PricesOmitZero
)

// PriceReadingFor returns the reading for an archive with the given manifest
// format version. An absent or unparseable version counts as older: only
// archives at INBPricesKeepZero or later declare it.
func PriceReadingFor(version string) PriceReading {
	majorPart, minorPart, _ := strings.Cut(version, ".")
	major, err := strconv.Atoi(majorPart)
	if err != nil {
		return PricesOmitZero
	}
	minor, err := strconv.Atoi(minorPart)
	if err != nil {
		minor = 0
	}
	if major > INBPricesKeepZero[0] || (major == INBPricesKeepZero[0] && minor >= INBPricesKeepZero[1]) {
		return PricesKeepZero
	}
	return PricesOmitZero
}

// INBManifest is the decoded manifest.json. Restore only reads the statistics
// and the location index; the signature block is informational (verification
// uses the server's own key, never this).
type INBManifest struct {
	ExportDate  string           `json:"exportDate"`
	ExportType  string           `json:"exportType"`
	Version     string           `json:"version"`
	Format      string           `json:"format"`
	Compression string           `json:"compression"`
	Signature   INBSignatureInfo `json:"signature"`
	Locations   []INBManifestLoc `json:"locations"`
	// UnassignedFile names the area-less commodities member (issue #1986), or ""
	// when the archive carries none. Informational here — restore dispatches by
	// member name (handleMember), so older archives without this field and the
	// member round-trip unchanged.
	UnassignedFile string `json:"unassignedFile,omitempty"`
	// FilesFile names the non-commodity files member (issue #2235), or "" when
	// the archive carries none. Informational here — restore dispatches by
	// member name, so a 2.0 archive without this field round-trips unchanged.
	FilesFile string `json:"filesFile,omitempty"`
	// DraftsFile names the drafts member (format 3.5). Informational, like
	// FilesFile.
	DraftsFile string `json:"draftsFile,omitempty"`
	// IntakeDocumentsFile names the delivered documents member (format
	// 3.7). Informational, like FilesFile.
	IntakeDocumentsFile    string `json:"intakeDocumentsFile,omitempty"`
	DocumentReferencesFile string `json:"documentReferencesFile,omitempty"`
	// Sellers are the archived sellers (format 3.3), absent from older
	// archives. Restore finds or creates each one before the first item.
	Sellers []INBSeller `json:"sellers,omitempty"`
	// ItemTypes are the archived item types (format 3.4), absent from older
	// archives. Restore maps each onto the destination group's types before
	// the first item.
	ItemTypes []INBItemType `json:"itemTypes,omitempty"`
	// CustomFields are the archived custom fields (format 3.6), absent from
	// older archives. Restore maps each onto a field of the destination
	// group before the first item.
	CustomFields []INBCustomField `json:"customFields,omitempty"`
	Statistics   INBManifestStats `json:"statistics"`
}

// INBCustomField is an archived custom field keyed by its immutable UUID.
// Mirrors backup/export.INBCustomField.
type INBCustomField struct {
	ID        string                   `json:"id"`
	Name      string                   `json:"name"`
	Type      string                   `json:"type"`
	Options   []INBCustomFieldOption   `json:"options,omitempty"`
	Templates []INBCustomFieldTemplate `json:"templates,omitempty"`
	SetEntry  string                   `json:"setEntry,omitempty"`
}

// INBCustomFieldOption mirrors backup/export.INBCustomFieldOption.
type INBCustomFieldOption struct {
	ID    string `json:"id"`
	Label string `json:"label"`
}

// INBCustomFieldTemplate mirrors backup/export.INBCustomFieldTemplate.
type INBCustomFieldTemplate struct {
	ItemType     string          `json:"itemType"`
	DefaultValue json.RawMessage `json:"defaultValue,omitempty"`
}

// INBItemType is an archived item type keyed by its slug, which
// INBCommodity.Type holds. Mirrors backup/export.INBItemType.
type INBItemType struct {
	Slug     string `json:"slug"`
	Name     string `json:"name,omitempty"`
	Icon     string `json:"icon,omitempty"`
	SetEntry string `json:"setEntry,omitempty"`
}

// INBSeller is an archived seller keyed by its immutable UUID. Mirrors
// backup/export.INBSeller.
type INBSeller struct {
	ID      string `json:"id"`
	Name    string `json:"name"`
	Website string `json:"website,omitempty"`
	Contact string `json:"contact,omitempty"`
	Note    string `json:"note,omitempty"`
}

// INBSignatureInfo is the informational signature descriptor.
type INBSignatureInfo struct {
	Algorithm   string `json:"algorithm"`
	PublicKey   string `json:"publicKey"`
	Fingerprint string `json:"fingerprint"`
}

// INBManifestLoc is one manifest location index entry.
type INBManifestLoc struct {
	ID   string `json:"id"`
	Name string `json:"name"`
	File string `json:"file"`
}

// INBManifestStats mirrors the export statistics.
type INBManifestStats struct {
	LocationCount  int   `json:"locationCount"`
	AreaCount      int   `json:"areaCount"`
	CommodityCount int   `json:"commodityCount"`
	ImageCount     int   `json:"imageCount"`
	InvoiceCount   int   `json:"invoiceCount"`
	ManualCount    int   `json:"manualCount"`
	FileCount      int   `json:"fileCount"`
	TotalFileSize  int64 `json:"totalFileSize"`
}

// INBLocationDoc is a decoded per-location document.
type INBLocationDoc struct {
	Location    INBLocation    `json:"location"`
	Areas       []INBArea      `json:"areas"`
	Commodities []INBCommodity `json:"commodities"`
}

// INBUnassignedDoc is the decoded area-less commodities document (issue #1986):
// a flat list of commodities whose AreaID is "" (mapped to a nil model AreaID by
// ConvertToCommodity). Mirrors backup/export.INBUnassignedDoc.
type INBUnassignedDoc struct {
	Commodities []INBCommodity `json:"commodities"`
}

// INBLocation is a location row keyed by immutable UUID.
type INBLocation struct {
	ID      string `json:"id"`
	Name    string `json:"name"`
	Address string `json:"address,omitempty"`
}

// INBArea is an area row; LocationID is the parent location UUID.
type INBArea struct {
	ID         string `json:"id"`
	Name       string `json:"name"`
	LocationID string `json:"locationId"`
}

// INBCommodity is a commodity row keyed by immutable UUID; AreaID is the parent
// area UUID. The three file-reference arrays carry the attached files.
type INBCommodity struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	ShortName string `json:"shortName,omitempty"`
	Brand     string `json:"brand,omitempty"`
	Model     string `json:"model,omitempty"`
	// SellerID is the archived seller's UUID; the processor resolves it
	// through the manifest's sellers, so ConvertToCommodity leaves it out.
	SellerID string `json:"sellerId,omitempty"`
	// CustomFields are the archived custom field values keyed by the
	// field's UUID; the processor maps them through the manifest's custom
	// fields, so ConvertToCommodity leaves them out.
	CustomFields           map[string]json.RawMessage `json:"customFields,omitempty"`
	Type                   string                     `json:"type,omitempty"`
	AreaID                 string                     `json:"areaId"`
	Count                  int                        `json:"count"`
	OriginalPrice          string                     `json:"originalPrice,omitempty"`
	OriginalPriceCurrency  string                     `json:"originalPriceCurrency,omitempty"`
	ConvertedOriginalPrice string                     `json:"convertedOriginalPrice,omitempty"`
	CurrentPrice           string                     `json:"currentPrice,omitempty"`
	SerialNumber           string                     `json:"serialNumber,omitempty"`
	ExtraSerialNumbers     []string                   `json:"extraSerialNumbers,omitempty"`
	PartNumbers            []string                   `json:"partNumbers,omitempty"`
	Tags                   []string                   `json:"tags,omitempty"`
	Status                 string                     `json:"status,omitempty"`
	PurchaseDate           string                     `json:"purchaseDate,omitempty"`
	RegisteredDate         string                     `json:"registeredDate,omitempty"`
	LastModifiedDate       string                     `json:"lastModifiedDate,omitempty"`
	URLs                   []string                   `json:"urls,omitempty"`
	Comments               string                     `json:"comments,omitempty"`
	Draft                  bool                       `json:"draft"`

	// Extended commodity fields (#534 round-trip parity). MUST keep json tags
	// identical to backup/export.INBCommodity. Warranty (#1554), terminal-status
	// metadata (#1611), acquisition provenance (#202) and the user-picked cover
	// photo (#1451) round-trip so a restored commodity is a lossless copy.
	WarrantyExpiresAt string `json:"warrantyExpiresAt,omitempty"`
	WarrantyNotes     string `json:"warrantyNotes,omitempty"`
	StatusDate        string `json:"statusDate,omitempty"`
	StatusNote        string `json:"statusNote,omitempty"`
	SalePrice         string `json:"salePrice,omitempty"`
	// AcquisitionPrice / AcquisitionCurrency are restored through the trusted
	// registry.WithRestoreAcquisition context seam (the normal write path nils
	// them), so ConvertToCommodity deliberately does NOT set them on the model —
	// the processor reads them off the DTO (RestoredAcquisition) and signals the
	// pair to Create via context, which writes it onto the fresh row.
	AcquisitionPrice    string `json:"acquisitionPrice,omitempty"`
	AcquisitionCurrency string `json:"acquisitionCurrency,omitempty"`
	// CoverFileID is the cover photo's immutable UUID; the processor re-resolves
	// it to the new file's DB id and patches the commodity after its files are
	// created (the file does not yet exist when the commodity row is created).
	CoverFileID string `json:"coverFileId,omitempty"`
	// AssetNumber is the item's number inside its group (asset ID "A-0042").
	// Like the acquisition pair it is server-managed, so ConvertToCommodity
	// leaves it unset: the processor hands it to Create through the trusted
	// registry.WithRestoreAssetNumber seam, which keeps it when the target
	// group has no item with that number yet. Zero (an archive written before
	// asset numbers) means the restored item gets the next free number.
	AssetNumber int `json:"assetNumber,omitempty"`

	Images    []INBFileRef `json:"images,omitempty"`
	Documents []INBFileRef `json:"documents,omitempty"`

	// The item's records (format 3.9). An older archive has none.
	Loans                []INBLoan                `json:"loans,omitempty"`
	ServiceRecords       []INBServiceRecord       `json:"serviceRecords,omitempty"`
	MaintenanceSchedules []INBMaintenanceSchedule `json:"maintenanceSchedules,omitempty"`
	SupplyLinks          []INBSupplyLink          `json:"supplyLinks,omitempty"`
	Reminders            []INBReminder            `json:"reminders,omitempty"`
}

// RecordCount is the number of loans, service records, maintenance
// schedules, supply links and reminders the item carries.
func (c *INBCommodity) RecordCount() int {
	return len(c.Loans) + len(c.ServiceRecords) + len(c.MaintenanceSchedules) + len(c.SupplyLinks) + len(c.Reminders)
}

// INBFileRef references a commodity-attached file. Path is the file's location
// inside the inner tar; the bytes follow as a separate tar member at that path.
// Name is the file's user-facing basename (the original File.Path stem, without
// extension) — kept distinct from Title so a restore reproduces the original
// filename rather than collapsing it onto the display title or the UUID.
type INBFileRef struct {
	ID           string   `json:"id"`
	Path         string   `json:"path"`
	Name         string   `json:"name,omitempty"`
	OriginalPath string   `json:"originalPath,omitempty"`
	Extension    string   `json:"extension,omitempty"`
	MimeType     string   `json:"mimeType,omitempty"`
	Title        string   `json:"title,omitempty"`
	Description  string   `json:"description,omitempty"`
	Tags         []string `json:"tags,omitempty"`
	CreatedAt    string   `json:"createdAt,omitempty"`
	UpdatedAt    string   `json:"updatedAt,omitempty"`
}

// INBFilesDoc is the decoded non-commodity files document (issue #2235): the
// group's location-/area-linked and standalone files. Mirrors
// backup/export.INBFilesDoc. Commodity attachments are NOT here — they stay
// nested under their commodity.
type INBFilesDoc struct {
	Files []INBEntityFileRef `json:"files"`
}

// INBDraftsDoc is the drafts document (format 3.5). Mirrors
// backup/export.INBDraftsDoc.
type INBDraftsDoc struct {
	Drafts []INBDraft `json:"drafts"`
}

// INBDraft is an archived open draft of a new item. ID is the draft's
// archive UUID, which the draft links of the files member name. The area_id
// and seller_id values carry the UUIDs of the archived area and seller.
// Mirrors backup/export.INBDraft.
type INBDraft struct {
	ID        string                      `json:"id"`
	ClientKey string                      `json:"clientKey"`
	Values    models.CommodityDraftValues `json:"values"`
	Revision  int                         `json:"revision"`
	CreatedAt string                      `json:"createdAt,omitempty"`
	UpdatedAt string                      `json:"updatedAt,omitempty"`
}

// Timestamps returns the archived creation and save times. A malformed
// timestamp is an error; an absent one is zero, for the registry to fill.
func (d *INBDraft) Timestamps() (createdAt, updatedAt time.Time, err error) {
	createdAt, err = parseInbTimestamp(d.CreatedAt)
	if err != nil {
		return time.Time{}, time.Time{}, errxtrace.Wrap("invalid createdAt", err, errx.Attrs("draft_id", d.ID))
	}
	updatedAt, err = parseInbTimestamp(d.UpdatedAt)
	if err != nil {
		return time.Time{}, time.Time{}, errxtrace.Wrap("invalid updatedAt", err, errx.Attrs("draft_id", d.ID))
	}
	return createdAt, updatedAt, nil
}

// INBIntakeDocumentsDoc is the delivered documents document (format 3.7).
// Mirrors backup/export.INBIntakeDocumentsDoc.
type INBIntakeDocumentsDoc struct {
	Documents []INBIntakeDocument `json:"documents"`
}

// INBIntakeDocument is an archived document another system delivered. DraftID
// and CommodityID are archive UUIDs of the draft and the item it made, when
// the archive carries them. Mirrors backup/export.INBIntakeDocument.
type INBIntakeDocument struct {
	ID                 string   `json:"id"`
	ExternalSystem     string   `json:"externalSystem"`
	ExternalInstance   string   `json:"externalInstance,omitempty"`
	ExternalDocumentID string   `json:"externalDocumentId"`
	SourceName         string   `json:"sourceName,omitempty"`
	SourceURL          string   `json:"sourceUrl,omitempty"`
	SourceTitle        string   `json:"sourceTitle,omitempty"`
	ReferenceSynced    bool     `json:"referenceSynced,omitempty"`
	PayloadHash        string   `json:"payloadHash"`
	DraftMade          bool     `json:"draftMade,omitempty"`
	DraftID            string   `json:"draftId,omitempty"`
	DraftRevision      *int     `json:"draftRevision,omitempty"`
	Scanned            bool     `json:"scanned,omitempty"`
	ScanDraftIDs       []string `json:"scanDraftIds,omitempty"`
	ScanCommodityIDs   []string `json:"scanCommodityIds,omitempty"`
	FileID             string   `json:"fileId,omitempty"`
	FileMetadata       string   `json:"fileMetadata,omitempty"`
	CommodityID        string   `json:"commodityId,omitempty"`
	CreatedAt          string   `json:"createdAt,omitempty"`
	UpdatedAt          string   `json:"updatedAt,omitempty"`
}

// Timestamps returns the archived creation and update times. A malformed
// timestamp is an error; an absent one is zero, for the registry to fill.
func (d *INBIntakeDocument) Timestamps() (createdAt, updatedAt time.Time, err error) {
	createdAt, err = parseInbTimestamp(d.CreatedAt)
	if err != nil {
		return time.Time{}, time.Time{}, errxtrace.Wrap("invalid createdAt", err, errx.Attrs("intake_document_id", d.ID))
	}
	updatedAt, err = parseInbTimestamp(d.UpdatedAt)
	if err != nil {
		return time.Time{}, time.Time{}, errxtrace.Wrap("invalid updatedAt", err, errx.Attrs("intake_document_id", d.ID))
	}
	return createdAt, updatedAt, nil
}

// INBEntityFileRef is a file reference carrying its own polymorphic link (issue
// #2235). LinkedEntityID is the linked location/area's IMMUTABLE UUID, which the
// processor maps to the destination DB id; "" marks a standalone file. Type and
// Category are carried verbatim because models.FileCategoryFromContext has no
// "area" and no standalone branch — re-deriving them would silently rewrite the
// user-visible category. MUST keep json tags identical to
// backup/export.INBEntityFileRef.
type INBEntityFileRef struct {
	INBFileRef

	LinkedEntityType string `json:"linkedEntityType,omitempty"`
	LinkedEntityID   string `json:"linkedEntityId,omitempty"`
	LinkedEntityMeta string `json:"linkedEntityMeta,omitempty"`
	Type             string `json:"type,omitempty"`
	Category         string `json:"category,omitempty"`
}

// INBFileLink is the resolved destination link for a restored file (issue #2235).
// Type is "commodity" | "location" | "area" | "draft" | "" (standalone); DBID is the
// destination entity's DB id (already mapped from the archive UUID) and Meta its
// bucket. FileType / Category are the archived models values, used verbatim when
// present and re-derived from the linked context only for older archives that did
// not carry them.
type INBFileLink struct {
	Type     string
	DBID     string
	Meta     string
	FileType string
	Category string
}

// ConvertToLocation converts an INBLocation to a models.Location. The ID is the
// immutable UUID; the caller stamps tenant/group/user context.
func (l *INBLocation) ConvertToLocation() *models.Location {
	return &models.Location{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
			EntityID: models.EntityID{UUID: l.ID},
		},
		Name:    l.Name,
		Address: l.Address,
	}
}

// ConvertToArea converts an INBArea to a models.Area. LocationID is left as the
// source UUID; the caller resolves it to the destination DB ID via IDMapping.
func (a *INBArea) ConvertToArea() *models.Area {
	return &models.Area{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
			EntityID: models.EntityID{UUID: a.ID},
		},
		Name:       a.Name,
		LocationID: a.LocationID,
	}
}

// ConvertToCommodity converts an INBCommodity to a models.Commodity. AreaID is
// left as the source UUID (mapped at the boundary: "" → nil for an area-less
// commodity, issue #1986; non-empty → a set pointer the caller then resolves to
// the destination DB ID). A malformed numeric field surfaces an error (tagged
// with the field name and the commodity UUID) rather than being silently coerced
// to zero, so a corrupt archive fails the restore instead of restoring wrong data.
//
// With PricesKeepZero an absent price is unknown and "0" is a known zero.
// PricesOmitZero reads an archive written before that distinction, which
// omits every zero price: an absent purchase price restores as the zero it
// was stored as, while an absent current or converted price, which at the
// time meant "not set", restores as unknown. That is the same reading the
// runtime backfill gives rows stored in a database of that age.
func (c *INBCommodity) ConvertToCommodity(reading PriceReading) (*models.Commodity, error) {
	originalPrice, err := parseDecimalPtr(c.OriginalPrice)
	if err != nil {
		return nil, errxtrace.Wrap("invalid originalPrice", err, errx.Attrs("commodity_id", c.ID))
	}
	if originalPrice == nil && reading == PricesOmitZero {
		originalPrice = new(decimal.Zero)
	}
	currentPrice, err := parseDecimalPtr(c.CurrentPrice)
	if err != nil {
		return nil, errxtrace.Wrap("invalid currentPrice", err, errx.Attrs("commodity_id", c.ID))
	}
	convertedPrice, err := parseDecimalPtr(c.ConvertedOriginalPrice)
	if err != nil {
		return nil, errxtrace.Wrap("invalid convertedOriginalPrice", err, errx.Attrs("commodity_id", c.ID))
	}

	commodity := &models.Commodity{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
			EntityID: models.EntityID{UUID: c.ID},
		},
		Name:                   c.Name,
		ShortName:              c.ShortName,
		Brand:                  c.Brand,
		Model:                  c.Model,
		Type:                   models.CommodityType(c.Type),
		AreaID:                 inbAreaIDPtr(c.AreaID),
		Count:                  c.Count,
		OriginalPrice:          originalPrice,
		OriginalPriceCurrency:  models.Currency(c.OriginalPriceCurrency),
		ConvertedOriginalPrice: convertedPrice,
		CurrentPrice:           currentPrice,
		SerialNumber:           c.SerialNumber,
		Status:                 models.CommodityStatus(c.Status),
		Comments:               c.Comments,
		Draft:                  c.Draft,
		ExtraSerialNumbers:     models.ValuerSlice[string](c.ExtraSerialNumbers),
		PartNumbers:            models.ValuerSlice[string](c.PartNumbers),
		Tags:                   models.ValuerSlice[string](c.Tags),
	}
	if len(c.URLs) > 0 {
		urls := make([]*models.URL, 0, len(c.URLs))
		for _, raw := range c.URLs {
			if u, err := models.URLParse(raw); err == nil {
				urls = append(urls, u)
			}
		}
		commodity.URLs = models.ValuerSlice[*models.URL](urls)
	}
	if c.PurchaseDate != "" {
		commodity.PurchaseDate = models.ToPDate(models.Date(c.PurchaseDate))
	}
	if c.RegisteredDate != "" {
		commodity.RegisteredDate = models.ToPDate(models.Date(c.RegisteredDate))
	}
	if c.LastModifiedDate != "" {
		commodity.LastModifiedDate = models.ToPDate(models.Date(c.LastModifiedDate))
	}

	// Extended commodity fields (#534). Warranty + terminal-status metadata are
	// plain columns the registry writes verbatim. Acquisition and cover are
	// handled by the processor (restore-only seam / post-files patch), so they
	// are intentionally NOT set here.
	if c.WarrantyExpiresAt != "" {
		commodity.WarrantyExpiresAt = models.ToPDate(models.Date(c.WarrantyExpiresAt))
	}
	commodity.WarrantyNotes = c.WarrantyNotes
	if c.StatusDate != "" {
		commodity.StatusDate = models.ToPDate(models.Date(c.StatusDate))
	}
	commodity.StatusNote = c.StatusNote
	salePrice, err := parseDecimalPtr(c.SalePrice)
	if err != nil {
		return nil, errxtrace.Wrap("invalid salePrice", err, errx.Attrs("commodity_id", c.ID))
	}
	commodity.SalePrice = salePrice

	return commodity, nil
}

// RestoredAcquisition returns the acquisition provenance pair (#202) decoded
// from the archive, or (nil, nil) when the archive carried neither. A
// non-empty-but-unparseable price surfaces an error so a corrupt archive fails
// the restore rather than silently dropping the frozen acquisition history. The
// caller signals the pair to Create via the trusted registry.WithRestoreAcquisition
// context seam, never the normal write path.
func (c *INBCommodity) RestoredAcquisition() (*decimal.Decimal, *models.Currency, error) {
	price, err := parseDecimalPtr(c.AcquisitionPrice)
	if err != nil {
		return nil, nil, errxtrace.Wrap("invalid acquisitionPrice", err, errx.Attrs("commodity_id", c.ID))
	}
	hasPrice := price != nil
	hasCurrency := c.AcquisitionCurrency != ""
	switch {
	case !hasPrice && !hasCurrency:
		// No acquisition provenance in the archive.
		return nil, nil, nil
	case hasPrice != hasCurrency:
		// The DB CHECK enforces both-or-neither, so a one-sided pair is a corrupt
		// archive — fail the restore rather than silently dropping the provenance.
		return nil, nil, errxtrace.ClassifyNew(
			"acquisition provenance is half-present (need both acquisitionPrice and acquisitionCurrency)",
			errx.Attrs("commodity_id", c.ID),
		)
	}
	currency := models.Currency(c.AcquisitionCurrency)
	return price, &currency, nil
}

// ConvertToFileEntity builds a models.FileEntity from an INBFileRef. links are
// the resolved destination links of the file — commodity, location and area
// attachments, one per archived reference that landed. An empty slice is a
// standalone file. blobKey is the re-minted destination blob key (under the
// importing tenant). The file's immutable UUID is preserved.
//
// Type/Category come from the archive when it carried them and fall back to the
// MIME/linked-context derivation (of the first link) for older archives that
// did not.
//
// A malformed createdAt/updatedAt timestamp surfaces an error (tagged with the
// field name and the file UUID) rather than being coerced to time.Now(), so a
// corrupt archive fails the restore instead of restoring wrong metadata.
func (r *INBFileRef) ConvertToFileEntity(links []INBFileLink, blobKey string) (*models.FileEntity, error) {
	createdAt, err := parseInbTimestamp(r.CreatedAt)
	if err != nil {
		return nil, errxtrace.Wrap("invalid createdAt", err, errx.Attrs("file_id", r.ID))
	}
	updatedAt, err := parseInbTimestamp(r.UpdatedAt)
	if err != nil {
		return nil, errxtrace.Wrap("invalid updatedAt", err, errx.Attrs("file_id", r.ID))
	}

	var first INBFileLink
	if len(links) > 0 {
		first = links[0]
	}
	var fileType models.FileType
	var category models.FileCategory
	for _, l := range links {
		if fileType == "" && l.FileType != "" {
			fileType = models.FileType(l.FileType)
		}
		if category == "" && l.Category != "" {
			category = models.FileCategory(l.Category)
		}
	}
	if fileType == "" {
		fileType = models.FileTypeFromMIME(r.MimeType)
	}
	if category == "" {
		category = models.FileCategoryFromContext(first.Type, first.Meta, r.MimeType)
	}

	fileLinks := make([]models.FileLink, 0, len(links))
	for _, l := range links {
		if l.Type == "" {
			continue
		}
		fileLinks = append(fileLinks, models.FileLink{EntityType: l.Type, EntityID: l.DBID, Meta: l.Meta})
	}

	return &models.FileEntity{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
			EntityID: models.EntityID{UUID: r.ID},
		},
		Title:       r.Title,
		Description: r.Description,
		Type:        fileType,
		Category:    category,
		Tags:        models.StringSlice(r.Tags),
		CreatedAt:   createdAt,
		UpdatedAt:   updatedAt,
		Links:       fileLinks,
		File: &models.File{
			Path:         fileBaseName(r),
			OriginalPath: blobKey,
			Ext:          r.Extension,
			MIMEType:     r.MimeType,
		},
	}, nil
}

// inbAreaIDPtr maps the wire AreaID to the model's nullable *string (issue
// #1986): "" (an area-less commodity) becomes nil, a UUID becomes a set pointer
// the caller resolves to the destination DB ID. The processor mirrors this at
// the model level (nil → unassigned path, set → area-mapped path).
func inbAreaIDPtr(areaUUID string) *string {
	if areaUUID == "" {
		return nil
	}
	return &areaUUID
}

// parseDecimalPtr parses a nullable decimal column (the three prices, SalePrice,
// AcquisitionPrice). An absent value (empty string) yields a nil pointer — the
// column stays NULL — while a non-empty but unparseable value surfaces an error
// rather than being coerced. A legitimate "0" round-trips as a set pointer
// holding zero, mirroring the exporter's nil-vs-zero distinction.
func parseDecimalPtr(s string) (*decimal.Decimal, error) {
	if s == "" {
		return nil, nil
	}
	d, err := decimal.NewFromString(s)
	if err != nil {
		return nil, errxtrace.Wrap("failed to parse decimal", err, errx.Attrs("value", s))
	}
	return &d, nil
}

// parseInbTimestamp parses an RFC3339 timestamp. An absent value (empty string)
// is valid and yields the zero time.Time; a non-empty but unparseable value
// surfaces an error rather than being silently coerced to time.Now(), which
// would fabricate a restored timestamp.
func parseInbTimestamp(s string) (time.Time, error) {
	if s == "" {
		return time.Time{}, nil
	}
	t, err := time.Parse(time.RFC3339, s)
	if err != nil {
		return time.Time{}, errxtrace.Wrap("failed to parse timestamp", err, errx.Attrs("value", s))
	}
	return t, nil
}

// fileBaseName derives the user-facing Path (filename without extension) for a
// restored file. The exporter records the original stem in Name; if an older
// archive lacks it we recover the stem from the archive member basename (Path
// minus extension), then fall back to the display Title, then the UUID.
func fileBaseName(r *INBFileRef) string {
	if r.Name != "" {
		return r.Name
	}
	if base := strings.TrimSuffix(path.Base(r.Path), r.Extension); base != "" && base != "." && base != "/" {
		return base
	}
	if r.Title != "" {
		return r.Title
	}
	return r.ID
}
