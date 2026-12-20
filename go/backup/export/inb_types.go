//go:build !legacy_xml_backup

package export

import "encoding/json"

// This file defines the JSON document schemas written into the inner tar of a
// signed `.inb` backup archive (issue #534). The same shapes are decoded on the
// restore side (see backup/restore/types/types_inb.go) — keep the two in sync.
//
// Identity rule: every id / foreign-key field carries the entity's IMMUTABLE
// UUID, never a volatile DB primary key, so a backup round-trips stably across
// databases.

// INBFormatVersion is the manifest `version` for the JSON `.inb` format. The
// MAJOR component is the compatibility contract the restore side enforces (see
// backup/restore/processor.checkInbFormatVersion): a reader accepts any archive
// whose major version it knows and rejects a higher one outright. MINOR bumps
// are additive-only — a new OPTIONAL member plus an optional manifest pointer,
// dispatched by member name — so a 2.0 archive still restores unchanged.
//
// 2.1 (#2235) added the non-commodity files member (INBFilesName): files linked
// to locations and areas, plus standalone files.
//
// 3.0 lets one file be referenced from several places: a file attached to
// several entities is referenced once per entity, and every reference names
// the same archive path, whose bytes appear once, after the first document
// that references them. A 2.x reader would keep only one of the references, or
// report the later ones as missing members, so the major version changes.
//
// 3.1 tells an unknown price from a known zero: a price member is absent when
// the price is unknown and "0" when it is a known zero. 3.0 omitted every zero
// price instead. A 3.1 reader reads a 3.0 archive by its old meaning (see the
// restore side's PriceReadingFor). A 3.1 archive needs a 3.1 reader: the
// released versions (v0.2.x) read at most 2.x and reject it, and a 3.0 reader
// would read unknown prices as zero and skip the items its validation
// rejects, such as a reviewed item without a purchase date.
//
// 3.2 adds an item's brand and model (INBCommodity.Brand and .Model), both
// optional. A 3.1 reader restores a 3.2 archive without them.
//
// 3.3 adds the group's sellers to the manifest (INBManifest.Sellers) and the
// seller an item was bought from (INBCommodity.SellerID), both optional. The
// sellers ride in the manifest because it is the first member, so a restore
// knows them before the first item names one, and because a new top-level
// member would reach an older reader's location handler. A 3.2 reader
// restores a 3.3 archive without sellers.
//
// 3.4 adds the group's item types to the manifest (INBManifest.ItemTypes).
// An item's type stays the slug it was, so a 3.3 reader restores a 3.4
// archive as before: the built-in types restore and an item whose type is a
// custom one fails as an item of an unknown type would.
//
// 3.5 adds the group's open drafts of new items (INBDraftsName) and the links
// of files to them: a draft's file is referenced from the files member with
// linked entity type "draft". A 3.4 reader restores a 3.5 archive without the
// drafts. It counts an error for the drafts member and one for each link to a
// draft, and leaves out a file that only drafts use.
//
// 3.6 adds the group's custom fields to the manifest (INBManifest.CustomFields)
// and an item's custom field values (INBCommodity.CustomFields), both
// optional. A draft's custom field values are archived like an item's. A 3.5
// reader restores a 3.6 archive without them.
//
// 3.7 adds the documents other systems delivered to the group
// (INBIntakeDocumentsName), so a restored group still knows them and a
// repeated delivery makes no second draft. A 3.6 reader restores a 3.7
// archive without them and counts an error for the member.
//
// 3.8 adds the entry of the item set (#1607) that created an item type or a
// custom field (INBItemType.SetEntry and INBCustomField.SetEntry), so a
// restored group can still remove the set. A 3.7 reader restores a 3.8
// archive without them, and the restored types and fields count as the
// group's own.
//
// 3.9 adds an item's loans, service records, maintenance schedules, supply
// links and reminders (INBCommodity.Loans, .ServiceRecords,
// .MaintenanceSchedules, .SupplyLinks and .Reminders), each with the UUID of
// the member who recorded it. They ride with their item, so a selection
// carries them too. A 3.8 reader restores a 3.9 archive without them.
//
// 3.10 adds external document references and their in-scope item links.
// The optional member is omitted whenever the archived items have none. A
// 3.9 reader reports an unsupported member and restores the supported data.
const INBFormatVersion = "3.10"

// INBManifestName is the inner-tar member holding the manifest document.
const INBManifestName = "manifest.json"

// INBUnassignedName is the inner-tar member holding the area-less ("unassigned")
// commodities document (issue #1986). Commodities with no area have no location
// home in the location-centric layout, so they are emitted here as a flat list.
// The member is written ONLY when at least one unassigned commodity is in scope,
// keeping archives with no unassigned items byte-stable (no empty member).
const INBUnassignedName = "unassigned-commodities.json"

// INBFilesPrefix is the inner-tar path prefix under which file bytes are stored.
// A commodity attachment lives at
// `files/<loc-slug>/<commodity-uuid>/<bucket>/<file-uuid>/<sanitized-name>` —
// the `<file-uuid>` segment is what keeps two same-named attachments of one
// commodity from colliding on a single member name.
const INBFilesPrefix = "files/"

// INBFilesName is the inner-tar member holding the NON-commodity files document
// (issue #2235): every group file that is not a commodity attachment — files
// linked to a location, an area or a draft, and standalone (unlinked) files. Commodity
// attachments are NOT repeated here; they stay nested under their commodity
// (INBCommodity.Images/Invoices/Manuals).
//
// The member deliberately lives UNDER the `files/` prefix rather than at the top
// level. An older reader dispatches any other top-level `*.json` member to its
// location-document handler, which would fail the whole restore on a document
// that carries no location — and on full_replace that happens AFTER the existing
// data was already wiped. Under `files/` the same reader routes it to its file
// handler, which finds no matching reference, counts one error, and carries on.
//
// It cannot collide with a file-BYTES member either: every byte member nests at
// least one level deeper under `files/` — commodity attachments under
// `<location-slug>/<commodity-uuid>/<bucket>/<file-uuid>/`, non-commodity ones
// under `_entity/…` or `_standalone/<file-uuid>/` — so no byte member is ever a
// direct `files/<name>` child, which is exactly what this document is.
//
// Written ONLY when at least one non-commodity file is in scope, so an archive
// without any stays byte-stable (no empty member, no manifest pointer).
const INBFilesName = INBFilesPrefix + "_index.json"

// INBDraftsName is the inner-tar member holding the group's open drafts of new
// items (#2812, format 3.5). It lives under the `files/` prefix for the same
// reason as INBFilesName: an older reader routes it to its file handler
// instead of its location handler. It is written after the location and
// unassigned documents, so the areas a draft names are restored before it,
// and before INBFilesName, so a draft exists when the links of its files
// are restored. Written only when a whole-group export has an open draft.
const INBDraftsName = INBFilesPrefix + "_drafts.json"

// INBIntakeDocumentsName is the inner-tar member holding the documents other
// systems delivered to the group (#2809, format 3.7). It lives under the
// `files/` prefix for the same reason as INBDraftsName, and is written after
// the location, unassigned and drafts members, so the items and drafts the
// documents name are restored before it. Written only when a whole-group
// export has a delivered document.
const INBIntakeDocumentsName = INBFilesPrefix + "_intake_documents.json"

// INBEntityFilesPrefix / INBStandaloneFilesPrefix are the archive homes of the
// non-commodity file BYTES (issue #2235):
//
//	files/_entity/<linked-type>/<entity-uuid>/<bucket>/<file-uuid>/<name>
//	files/_standalone/<file-uuid>/<name>
//
// Both keep a `<file-uuid>` segment for the same anti-collision reason as the
// commodity layout, and both are run through blobkeys.SanitizeArchivePath.
const (
	INBEntityFilesPrefix     = INBFilesPrefix + "_entity/"
	INBStandaloneFilesPrefix = INBFilesPrefix + "_standalone/"
)

// INBManifest is the top-level descriptor written as manifest.json. It records
// the format, the signing key the archive was signed with (informational only —
// restore verifies against the server's own key, never this), the per-location
// member index, and aggregate statistics.
//
// compressedSize is intentionally OMITTED: the manifest lives inside the very
// gzip stream whose size it would describe, so it is unknowable at write time.
// The final `.inb` size is recorded on Export.FileSize instead.
type INBManifest struct {
	ExportDate  string           `json:"exportDate"`
	ExportType  string           `json:"exportType"`
	Version     string           `json:"version"`
	Format      string           `json:"format"`
	Compression string           `json:"compression"`
	Signature   INBSignatureInfo `json:"signature"`
	Locations   []INBManifestLoc `json:"locations"`
	// UnassignedFile names the inner-tar member holding the area-less
	// commodities document (issue #1986), or "" when the archive contains no
	// unassigned commodities (then the member is absent entirely). Restore
	// keys off member names and tolerates its absence, so older archives
	// without this field round-trip unchanged.
	UnassignedFile string `json:"unassignedFile,omitempty"`
	// FilesFile names the inner-tar member holding the non-commodity files
	// document (issue #2235), or "" when the archive carries no location-,
	// area-linked or standalone file (then the member is absent entirely).
	// Restore keys off member names, so a 2.0 archive without this field
	// round-trips unchanged.
	FilesFile string `json:"filesFile,omitempty"`
	// DraftsFile names the drafts member (format 3.5), or "" when the
	// archive carries no draft.
	DraftsFile string `json:"draftsFile,omitempty"`
	// IntakeDocumentsFile names the delivered documents member (format
	// 3.7), or "" when the archive carries none.
	IntakeDocumentsFile string `json:"intakeDocumentsFile,omitempty"`
	// DocumentReferencesFile names the member of external document links.
	DocumentReferencesFile string `json:"documentReferencesFile,omitempty"`
	// Sellers are the group's sellers (format 3.3): every seller in a
	// whole-group export, and the sellers the exported items name in a
	// selected-items export. Omitted when there is none.
	Sellers []INBSeller `json:"sellers,omitempty"`
	// ItemTypes are the group's item types (format 3.4): every type in a
	// whole-group export, and the types the exported items have in a
	// selected-items export.
	ItemTypes []INBItemType `json:"itemTypes,omitempty"`
	// CustomFields are the group's custom fields (format 3.6): every field
	// in a whole-group export, and the fields the exported items have a
	// value of in a selected-items export. Omitted when there is none.
	CustomFields []INBCustomField `json:"customFields,omitempty"`
	Statistics   INBManifestStats `json:"statistics"`
}

// INBCustomField is a custom field keyed by its immutable UUID, which the
// keys of INBCommodity.CustomFields refer to. Type never changes. A select
// field's options keep their IDs, which its values hold.
type INBCustomField struct {
	ID        string                   `json:"id"`
	Name      string                   `json:"name"`
	Type      string                   `json:"type"`
	Options   []INBCustomFieldOption   `json:"options,omitempty"`
	Templates []INBCustomFieldTemplate `json:"templates,omitempty"`
	// SetEntry is the entry of the item set that created the field, absent
	// for a field a member added (format 3.8).
	SetEntry string `json:"setEntry,omitempty"`
}

// INBCustomFieldOption is one choice of a select field.
type INBCustomFieldOption struct {
	ID    string `json:"id"`
	Label string `json:"label"`
}

// INBCustomFieldTemplate is an item type, by its slug, whose form shows the
// field, with the value the form prefills (absent when there is none).
type INBCustomFieldTemplate struct {
	ItemType     string          `json:"itemType"`
	DefaultValue json.RawMessage `json:"defaultValue,omitempty"`
}

// INBItemType is an item type keyed by its slug, which INBCommodity.Type
// holds. Name is empty for a built-in type that keeps its default name.
type INBItemType struct {
	Slug string `json:"slug"`
	Name string `json:"name,omitempty"`
	Icon string `json:"icon,omitempty"`
	// SetEntry is the entry of the item set that created the type, absent
	// for any other type (format 3.8).
	SetEntry string `json:"setEntry,omitempty"`
}

// INBSeller is a seller keyed by its immutable UUID, which
// INBCommodity.SellerID refers to.
type INBSeller struct {
	ID      string `json:"id"`
	Name    string `json:"name"`
	Website string `json:"website,omitempty"`
	Contact string `json:"contact,omitempty"`
	Note    string `json:"note,omitempty"`
}

// INBSignatureInfo records the signing algorithm + the public key (base64) and
// its fingerprint. Purely informational: it lets an offline tool identify which
// key signed the archive, but restore always verifies against the server's own
// configured key.
type INBSignatureInfo struct {
	Algorithm   string `json:"algorithm"`
	PublicKey   string `json:"publicKey"`
	Fingerprint string `json:"fingerprint"`
}

// INBManifestLoc is the manifest's per-location index entry: the location UUID,
// its display name, and the inner-tar member holding its full JSON document.
type INBManifestLoc struct {
	ID   string `json:"id"`
	Name string `json:"name"`
	File string `json:"file"`
}

// INBManifestStats mirrors the export statistics surfaced on the Export record.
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

// INBLocationDoc is the document written as a per-location tar member
// (`location-<slug>-<uuid>.json`). It carries the location, its areas, and the
// commodities under those areas — each commodity bundling its image/invoice/
// manual file references.
type INBLocationDoc struct {
	Location    INBLocation    `json:"location"`
	Areas       []INBArea      `json:"areas"`
	Commodities []INBCommodity `json:"commodities"`
}

// INBUnassignedDoc is the document written as the INBUnassignedName member: a
// flat list of area-less commodities (issue #1986). Each INBCommodity has its
// AreaID set to "" (the empty wire value for "no area"); the restore side maps
// that back to a nil model AreaID via ConvertToCommodity.
type INBUnassignedDoc struct {
	Commodities []INBCommodity `json:"commodities"`
}

// INBLocation is a location row keyed by its immutable UUID.
type INBLocation struct {
	ID      string `json:"id"`
	Name    string `json:"name"`
	Address string `json:"address,omitempty"`
}

// INBArea is an area row; LocationID is the parent location's immutable UUID.
type INBArea struct {
	ID         string `json:"id"`
	Name       string `json:"name"`
	LocationID string `json:"locationId"`
}

// INBCommodity is a commodity row keyed by its immutable UUID; AreaID is the
// parent area's immutable UUID, or "" for an area-less ("unassigned") commodity
// emitted in the INBUnassignedDoc member (issue #1986). The three file-reference
// arrays carry the commodity's attached images / invoices / manuals.
type INBCommodity struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	ShortName string `json:"shortName,omitempty"`
	Brand     string `json:"brand,omitempty"`
	Model     string `json:"model,omitempty"`
	SellerID  string `json:"sellerId,omitempty"`
	// CustomFields are the item's custom field values (format 3.6), keyed
	// by the field's UUID, each in the form the API writes it, except that
	// a link to another item holds that item's UUID.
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

	// Extended commodity fields (#534 round-trip parity). Warranty (#1554),
	// terminal-status metadata (#1611), acquisition provenance (#202), and the
	// user-picked cover photo (#1451) all round-trip so a restored commodity is
	// a lossless copy of the exported one.
	WarrantyExpiresAt string `json:"warrantyExpiresAt,omitempty"`
	WarrantyNotes     string `json:"warrantyNotes,omitempty"`
	StatusDate        string `json:"statusDate,omitempty"`
	StatusNote        string `json:"statusNote,omitempty"`
	SalePrice         string `json:"salePrice,omitempty"`
	// AcquisitionPrice / AcquisitionCurrency are the write-once acquisition
	// provenance pair (#202). They are restored through the trusted
	// registry.WithRestoreAcquisition context seam, never the normal write path.
	AcquisitionPrice    string `json:"acquisitionPrice,omitempty"`
	AcquisitionCurrency string `json:"acquisitionCurrency,omitempty"`
	// CoverFileID is the IMMUTABLE UUID of the commodity's user-picked cover
	// photo (#1451). Stored as a UUID (not the volatile cover_file_id DB key)
	// so it round-trips stably; the restore side re-resolves it to the new
	// file's DB id after the commodity's files are recreated.
	CoverFileID string `json:"coverFileId,omitempty"`
	// AssetNumber is the item's number inside its group (asset ID "A-0042"),
	// so the labels already printed keep matching after a restore. The restore
	// side passes it through registry.WithRestoreAssetNumber; omitted for an
	// item that has no number yet.
	AssetNumber int `json:"assetNumber,omitempty"`

	Images    []INBFileRef `json:"images,omitempty"`
	Documents []INBFileRef `json:"documents,omitempty"`

	// The item's records (format 3.9), oldest first, except the supply
	// links, which keep their list order.
	Loans                []INBLoan                `json:"loans,omitempty"`
	ServiceRecords       []INBServiceRecord       `json:"serviceRecords,omitempty"`
	MaintenanceSchedules []INBMaintenanceSchedule `json:"maintenanceSchedules,omitempty"`
	SupplyLinks          []INBSupplyLink          `json:"supplyLinks,omitempty"`
	Reminders            []INBReminder            `json:"reminders,omitempty"`
}

// INBLoan is an archived loan of an item (format 3.9). AuthorID is the UUID
// of the member who recorded it, who gets its reminder emails; it is empty
// when that account is gone. The reminder flags say which reminder emails
// were sent, so a restore does not send them again. Mirrors
// backup/restore/types.INBLoan.
type INBLoan struct {
	ID                  string `json:"id"`
	AuthorID            string `json:"authorId,omitempty"`
	BorrowerName        string `json:"borrowerName"`
	BorrowerContact     string `json:"borrowerContact,omitempty"`
	BorrowerNote        string `json:"borrowerNote,omitempty"`
	LentAt              string `json:"lentAt"`
	DueBackAt           string `json:"dueBackAt,omitempty"`
	ReturnedAt          string `json:"returnedAt,omitempty"`
	ReminderSentDueSoon bool   `json:"reminderSentDueSoon,omitempty"`
	ReminderSentOverdue bool   `json:"reminderSentOverdue,omitempty"`
}

// INBServiceRecord is an archived service record of an item (format 3.9),
// with AuthorID and the reminder flags as on INBLoan. CostAmount is a
// decimal string, empty when no cost was recorded. Mirrors
// backup/restore/types.INBServiceRecord.
type INBServiceRecord struct {
	ID                  string `json:"id"`
	AuthorID            string `json:"authorId,omitempty"`
	ProviderName        string `json:"providerName"`
	ProviderContact     string `json:"providerContact,omitempty"`
	Reason              string `json:"reason,omitempty"`
	SentAt              string `json:"sentAt"`
	ExpectedReturnAt    string `json:"expectedReturnAt,omitempty"`
	ReturnedAt          string `json:"returnedAt,omitempty"`
	CostAmount          string `json:"costAmount,omitempty"`
	CostCurrency        string `json:"costCurrency,omitempty"`
	ReminderSentDueSoon bool   `json:"reminderSentDueSoon,omitempty"`
	ReminderSentOverdue bool   `json:"reminderSentOverdue,omitempty"`
}

// INBMaintenanceSchedule is an archived maintenance schedule of an item
// (format 3.9). Mirrors backup/restore/types.INBMaintenanceSchedule.
type INBMaintenanceSchedule struct {
	ID           string `json:"id"`
	AuthorID     string `json:"authorId,omitempty"`
	Title        string `json:"title"`
	IntervalDays int    `json:"intervalDays"`
	NextDueAt    string `json:"nextDueAt"`
	LastDoneAt   string `json:"lastDoneAt,omitempty"`
	Notes        string `json:"notes,omitempty"`
	Enabled      bool   `json:"enabled"`
}

// INBSupplyLink is an archived supply link of an item (format 3.9). Mirrors
// backup/restore/types.INBSupplyLink.
type INBSupplyLink struct {
	ID        string `json:"id"`
	AuthorID  string `json:"authorId,omitempty"`
	Label     string `json:"label"`
	URL       string `json:"url"`
	Notes     string `json:"notes,omitempty"`
	SortOrder int    `json:"sortOrder"`
}

// INBReminder is an archived reminder of an item (format 3.9). Its author is
// the only one it emails. Mirrors backup/restore/types.INBReminder.
type INBReminder struct {
	ID               string `json:"id"`
	AuthorID         string `json:"authorId,omitempty"`
	Title            string `json:"title"`
	DueOn            string `json:"dueOn"`
	RemindDaysBefore []int  `json:"remindDaysBefore,omitempty"`
	RepeatUnit       string `json:"repeatUnit"`
	RepeatInterval   int    `json:"repeatInterval"`
}

// INBFileRef is a reference to a commodity-attached file. Path is the file's
// location inside the inner tar (`files/<loc>/<commodity>/<bucket>/<name>`);
// the actual bytes follow as a separate tar member at that path. A file
// attached to several entities has one reference per entity, all with the same
// ID and Path; the path is the one of the first reference written. Name is the
// file's user-facing basename (the original File.Path stem) preserved so a
// restore reproduces the original filename rather than the display Title or the
// UUID. OriginalPath records the source blob key (informational) — the restore
// side never reuses it as a destination, always re-minting a key under the
// importing tenant.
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

// INBFilesDoc is the document written as the INBFilesName member (issue #2235):
// the group's NON-commodity files. Commodity attachments are not repeated here —
// they stay nested under their commodity.
type INBFilesDoc struct {
	Files []INBEntityFileRef `json:"files"`
}

// INBDraftsDoc is the document written as the INBDraftsName member.
type INBDraftsDoc struct {
	Drafts []INBDraft `json:"drafts"`
}

// INBDraft is an open draft of a new item. ID is the draft's UUID, which the
// files member names as the linked entity of the draft's files; the restore
// gives the draft new ids. Values are the form values as stored, except
// area_id and seller_id, which carry the UUID of the area and the seller
// instead of their DB id and are left out when they name neither.
type INBDraft struct {
	ID        string         `json:"id"`
	ClientKey string         `json:"clientKey"`
	Values    map[string]any `json:"values"`
	Revision  int            `json:"revision"`
	CreatedAt string         `json:"createdAt,omitempty"`
	UpdatedAt string         `json:"updatedAt,omitempty"`
}

// INBIntakeDocumentsDoc is the document written as the INBIntakeDocumentsName
// member.
type INBIntakeDocumentsDoc struct {
	Documents []INBIntakeDocument `json:"documents"`
}

// INBIntakeDocument is a document another system delivered to the group. The
// external system, instance and document id identify it. DraftID is the UUID
// of the draft the delivery made when the archive carries that draft, and
// CommodityID the UUID of the item the draft became when the archive carries
// that item. DraftMade remembers completed work whose target is omitted, so
// a repeated delivery after restore cannot create a draft for it. FileID refers
// to the delivered file when the archive carries it. Intake sessions are not
// backed up.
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

// INBEntityFileRef is a file reference that carries its OWN polymorphic link, so
// the restore side can recreate the link with the original entity type, entity
// and meta instead of assuming a commodity attachment (issue #2235).
//
// LinkedEntityID is the linked entity's IMMUTABLE UUID — never the volatile
// entity DB key, which is regenerated on restore. Restore maps
// it back to the destination DB id through the location/area ID mapping.
//
// Type and Category are carried EXPLICITLY: models.FileCategoryFromContext has
// no "area" and no standalone branch, so re-deriving them on the restore side
// would silently rewrite the user-visible category.
type INBEntityFileRef struct {
	INBFileRef

	// LinkedEntityType is "location", "area", "draft" (format 3.5), or "" for
	// a standalone file.
	LinkedEntityType string `json:"linkedEntityType,omitempty"`
	// LinkedEntityID is the linked location, area or draft UUID; "" for a
	// standalone file.
	LinkedEntityID string `json:"linkedEntityId,omitempty"`
	// LinkedEntityMeta is the location/area bucket ("images" or "files") or
	// the draft bucket ("images" or "documents"); "" for a standalone file.
	LinkedEntityMeta string `json:"linkedEntityMeta,omitempty"`
	// Type / Category are the models.FileType / models.FileCategory values as
	// stored, carried verbatim so they round-trip losslessly.
	Type     string `json:"type,omitempty"`
	Category string `json:"category,omitempty"`
}
