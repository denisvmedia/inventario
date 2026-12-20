package models

import (
	"context"
	"fmt"
	"net/url"
	"slices"
	"strings"
	"time"

	"github.com/jellydator/validation"

	"go.5x5.cz/inventario/models/rules"
)

var (
	_ validation.Validatable            = (*IntakeDocument)(nil)
	_ validation.ValidatableWithContext = (*IntakeDocument)(nil)
	_ TenantGroupAwareIDable            = (*IntakeDocument)(nil)
)

// Limits on the values another system delivers with a document.
const (
	// IntakeSourceNameMaxRunes caps the display name of the other system.
	IntakeSourceNameMaxRunes = 100
	// IntakeSourceURLMaxLength caps the link to the document in the other
	// system.
	IntakeSourceURLMaxLength = 2048
)

// IntakeDocumentState says what became of a delivered document.
type IntakeDocumentState string

// IntakeDeliveryOutcome describes what one call did to a delivered document.
type IntakeDeliveryOutcome string

const (
	IntakeDeliveryCreated   IntakeDeliveryOutcome = "created"
	IntakeDeliveryUnchanged IntakeDeliveryOutcome = "unchanged"
	IntakeDeliveryUpdated   IntakeDeliveryOutcome = "updated"
	IntakeDeliveryIgnored   IntakeDeliveryOutcome = "ignored"
)

// IntakeDeliveryIgnoredReason explains why a changed delivery was ignored.
type IntakeDeliveryIgnoredReason string

const (
	IntakeDeliveryDraftEdited   IntakeDeliveryIgnoredReason = "draft_edited"
	IntakeDeliveryItem          IntakeDeliveryIgnoredReason = "item"
	IntakeDeliveryRemoved       IntakeDeliveryIgnoredReason = "removed"
	IntakeDeliveryScanned       IntakeDeliveryIgnoredReason = "scanned"
	IntakeDeliveryTargetChanged IntakeDeliveryIgnoredReason = "target_changed"
)

const (
	// IntakeDocumentPending has no draft yet: the delivery stopped before it
	// made one, and a repeat of it finishes the work.
	IntakeDocumentPending IntakeDocumentState = "pending"
	// IntakeDocumentBatch waits for a scan or review in a delivered batch.
	IntakeDocumentBatch IntakeDocumentState = "batch"
	// IntakeDocumentDraft has an open draft waiting for review.
	IntakeDocumentDraft IntakeDocumentState = "draft"
	// IntakeDocumentItem became an item.
	IntakeDocumentItem IntakeDocumentState = "item"
	// IntakeDocumentRemoved had its draft discarded or its item deleted. A
	// repeat of the delivery does not bring it back.
	IntakeDocumentRemoved IntakeDocumentState = "removed"
)

// IntakeDocument is a document another system delivered to the group through
// the intake endpoint (#2809), such as an invoice kept in Paperless-ngx.
// ExternalSystem, ExternalInstance and ExternalDocumentID identify it: the
// name of the system, the installation (usually its base URL) and the
// document's id there. Together with the group they are unique, so a delivery
// the other system repeats finds the document it made before.
//
// The document is the delivery's lasting record. Deleting the intake session
// that carried it, discarding its draft or promoting the draft to an item
// leaves the document in place, so a repeated delivery never makes a second
// draft. DraftID is the draft the delivery made; CommodityID is the item that
// draft became, set by the promotion in the transaction that creates the item.
// Neither has a foreign key: a draft can be discarded and an item deleted. A
// DraftID that is set but empty marks a delivery whose draft the document
// cannot name: a backup restore did not bring the draft back, or the intake
// session was deleted before the document recorded it. The document still
// counts as delivered, and a repeat makes nothing.
//
// The document's identity, the other system, its instance and the document
// id there, is not the identity of the product it describes: the product is
// a candidate of the intake session, with an id of its own. The draft the
// delivery makes carries a client key derived from the document's identity
// (DraftClientKey), not from the candidate. The candidate goes when the
// member deletes the session, and a delivery that stopped before it recorded
// its draft still finds that draft by the key.
//
// PayloadHash fingerprints what was delivered, the values and the file's
// content, and is required. A repeat with the same fingerprint is a replay;
// a different fingerprint means the document changed. The delivery can
// refresh its original draft while the draft is still untouched.
//
//ptah:schema:rls:enable table="intake_documents" comment="Enable RLS for multi-tenant intake document isolation"
//ptah:schema:rls:policy name="intake_document_isolation" table="intake_documents" for="ALL" to="inventario_app" using="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND group_id = get_current_group_id() AND get_current_group_id() IS NOT NULL AND get_current_group_id() != ''" with_check="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND group_id = get_current_group_id() AND get_current_group_id() IS NOT NULL AND get_current_group_id() != ''" comment="Ensures intake documents can only be accessed and modified by their tenant and group with required contexts"
//ptah:schema:rls:policy name="intake_document_background_worker_access" table="intake_documents" for="ALL" to="inventario_background_worker" using="true" with_check="true" comment="Allows background workers to read and purge intake documents across all groups"
//ptah:schema:table name="intake_documents"
type IntakeDocument struct {
	//ptah:embedded mode="inline"
	TenantGroupAwareEntityID

	//ptah:schema:field name="external_system" type="TEXT" not_null="true"
	ExternalSystem string `json:"external_system" db:"external_system"`

	//ptah:schema:field name="external_instance" type="TEXT" not_null="true" default=""
	ExternalInstance string `json:"external_instance" db:"external_instance"`

	//ptah:schema:field name="external_document_id" type="TEXT" not_null="true"
	ExternalDocumentID string `json:"external_document_id" db:"external_document_id"`

	// SourceName is how the other system is shown, e.g. "Paperless-ngx".
	//ptah:schema:field name="source_name" type="TEXT" not_null="true" default=""
	SourceName string `json:"source_name" db:"source_name"`

	// SourceURL links to the document in the other system. It is stored and
	// shown, never fetched.
	//ptah:schema:field name="source_url" type="TEXT" not_null="true" default=""
	SourceURL string `json:"source_url" db:"source_url"`

	//ptah:schema:field name="source_title" type="TEXT" not_null="true" default=""
	SourceTitle string `json:"-" db:"source_title" userinput:"false"`

	// ReferenceSynced records that the delivery's reference has been
	// associated. Replays must respect a member's later unlink.
	//ptah:schema:field name="reference_synced" type="BOOLEAN" not_null="true" default="false"
	ReferenceSynced bool `json:"-" db:"reference_synced" userinput:"false"`

	//ptah:schema:field name="payload_hash" type="TEXT" not_null="true"
	PayloadHash string `json:"-" db:"payload_hash" userinput:"false"`

	// FileID is the delivered file, stored as a file of the group.
	//ptah:schema:field name="file_id" type="TEXT"
	FileID *string `json:"file_id" db:"file_id" userinput:"false" extensions:"x-nullable=true"`

	// SessionID is the intake session that carried the delivery. The
	// session can be deleted, so there is no foreign key.
	//ptah:schema:field name="session_id" type="TEXT"
	SessionID *string `json:"session_id" db:"session_id" userinput:"false" extensions:"x-nullable=true"`

	// A scanned document can produce several independently reviewed items.
	//ptah:schema:field name="scanned" type="BOOLEAN" not_null="true" default="false"
	Scanned bool `json:"-" db:"scanned" userinput:"false"`

	//ptah:schema:field name="scan_draft_ids" type="JSONB"
	ScanDraftIDs StringSlice `json:"scan_draft_ids,omitempty" db:"scan_draft_ids" userinput:"false"`

	//ptah:schema:field name="scan_commodity_ids" type="JSONB"
	ScanCommodityIDs StringSlice `json:"scan_commodity_ids,omitempty" db:"scan_commodity_ids" userinput:"false"`

	//ptah:schema:field name="draft_id" type="TEXT"
	DraftID *string `json:"draft_id" db:"draft_id" userinput:"false" extensions:"x-nullable=true"`

	// DraftRevision is the draft revision written by the last delivery.
	// Legacy records have no revision and cannot overwrite a draft.
	//ptah:schema:field name="draft_revision" type="INTEGER"
	DraftRevision *int `json:"-" db:"draft_revision" userinput:"false"`

	// FileMetadata is a snapshot of the delivered file's editable metadata
	// and the link the delivery made to its draft.
	// It is empty when there was no file or the legacy delivery did not
	// record a baseline.
	//ptah:schema:field name="file_metadata" type="TEXT" not_null="true" default=""
	FileMetadata string `json:"-" db:"file_metadata" userinput:"false"`

	//ptah:schema:field name="commodity_id" type="TEXT"
	CommodityID *string `json:"commodity_id" db:"commodity_id" userinput:"false" extensions:"x-nullable=true"`

	//ptah:schema:field name="created_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	CreatedAt time.Time `json:"created_at" db:"created_at" userinput:"false"`

	//ptah:schema:field name="updated_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	UpdatedAt time.Time `json:"updated_at" db:"updated_at" userinput:"false"`
}

// DraftClientKey is the client key of the draft the delivery makes, the
// same as IntakeSource.DraftClientKey gives the delivered source.
func (d *IntakeDocument) DraftClientKey() string {
	return IntakeDeliveredDraftClientKey(d.ExternalSystem, d.ExternalInstance, d.ExternalDocumentID)
}

// ReferenceTargets identifies the rows that can carry the delivery's link.
// The associations of a scanned delivery do not use the single-draft fields.
func (d *IntakeDocument) ReferenceTargets() (draftIDs, itemIDs []string) {
	if d.Scanned {
		return d.ScanDraftIDs, d.ScanCommodityIDs
	}
	if d.CommodityID != nil {
		return nil, []string{*d.CommodityID}
	}
	if d.DraftID != nil {
		return []string{*d.DraftID}, nil
	}
	return nil, nil
}

// IntakeFileMetadata captures user-editable file metadata and its update
// time. A rename or retag still counts after a member restores the old values.
func IntakeFileMetadata(file *FileEntity) string {
	tags := slices.Clone(file.Tags)
	slices.Sort(tags)
	// Match the precision of PostgreSQL timestamps on both backends.
	updated := file.UpdatedAt.UTC().Truncate(time.Microsecond).Format(time.RFC3339Nano)
	return fmt.Sprintf("%q:%q:%q:%q:%q", file.Title, file.Description, file.Category, tags, updated)
}

// IntakeDraftFileMetadata binds a file snapshot to the link the delivery
// made. The quoted file fields cannot contain a literal newline.
func IntakeDraftFileMetadata(fileMetadata string, link FileLink) string {
	return fmt.Sprintf("%s\n%q:%q", fileMetadata, link.UUID, link.Meta)
}

func (d *IntakeDocument) HasDeliveredDraftLink() bool {
	return strings.ContainsRune(d.FileMetadata, '\n')
}

// IntakeDocumentIndexes defines the postgres indexes for intake_documents.
type IntakeDocumentIndexes struct {
	//ptah:schema:index name="idx_intake_documents_reference_pending" fields="id" table="intake_documents" condition="NOT reference_synced AND source_url <> ''"
	_ int

	//ptah:schema:index name="idx_intake_documents_scan_drafts" fields="scan_draft_ids" type="GIN" table="intake_documents"
	_ int

	//ptah:schema:index name="idx_intake_documents_scan_items" fields="scan_commodity_ids" type="GIN" table="intake_documents"
	_ int

	// Unique index for the immutable UUID.
	//ptah:schema:index name="idx_intake_documents_uuid" fields="uuid" unique="true" table="intake_documents"
	_ int

	// One document per external identity in a group: a repeated delivery
	// finds the document it made.
	//ptah:schema:index name="idx_intake_documents_external" fields="group_id,external_system,external_instance,external_document_id" unique="true" table="intake_documents"
	_ int

	// A draft shows the document it came from.
	//ptah:schema:index name="idx_intake_documents_group_draft" fields="group_id,draft_id" table="intake_documents" condition="draft_id IS NOT NULL"
	_ int

	// An item shows the document it came from; the promotion finds the
	// document by its draft.
	//ptah:schema:index name="idx_intake_documents_group_commodity" fields="group_id,commodity_id" table="intake_documents" condition="commodity_id IS NOT NULL"
	_ int

	// Composite index for tenant+group RLS-filtered queries and the purges.
	//ptah:schema:index name="idx_intake_documents_tenant_group" fields="tenant_id,group_id" table="intake_documents"
	_ int
}

func (*IntakeDocument) Validate() error {
	return ErrMustUseValidateWithContext
}

// ValidateWithContext checks a stored document.
func (d *IntakeDocument) ValidateWithContext(ctx context.Context) error {
	if err := validation.ValidateStructWithContext(ctx, d,
		validation.Field(&d.TenantGroupAwareEntityID),
	); err != nil {
		return err
	}
	return d.ValidateFields(ctx)
}

// ValidateFields checks the delivered fields and the fingerprint, before the
// registry fills in the tenant, the group and the author.
func (d *IntakeDocument) ValidateFields(ctx context.Context) error {
	return validation.ValidateStructWithContext(ctx, d,
		// Bytes: see IntakeExternalValueMaxLength.
		validation.Field(&d.ExternalSystem, rules.NotEmpty, validation.Length(1, IntakeExternalValueMaxLength)),
		validation.Field(&d.ExternalInstance, validation.Length(0, IntakeExternalValueMaxLength)),                   // Bytes: see IntakeExternalValueMaxLength.
		validation.Field(&d.ExternalDocumentID, rules.NotEmpty, validation.Length(1, IntakeExternalValueMaxLength)), // Bytes: see IntakeExternalValueMaxLength.
		validation.Field(&d.SourceName, validation.RuneLength(0, IntakeSourceNameMaxRunes)),
		validation.Field(&d.SourceURL, validation.RuneLength(0, IntakeSourceURLMaxLength), IntakeSourceURLRule),
		validation.Field(&d.PayloadHash, rules.NotEmpty),
	)
}

// IntakeSourceURLRule accepts an empty value or an absolute http(s) URL with
// a host and without credentials. The URL is shown as a link, so a userinfo
// part would put another system's password on the item page.
var IntakeSourceURLRule = validation.By(func(value any) error {
	s, _ := value.(string)
	if s == "" {
		return nil
	}
	if err := validateAbsoluteHTTPURL(s); err != nil {
		return err
	}
	if u, err := url.Parse(s); err != nil || u.User != nil {
		return errURLCredentials
	}
	return nil
})

var errURLCredentials = validation.NewError("validation_url_credentials", "must not carry a user name or password")
