package models

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"net/url"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jellydator/validation"

	"go.5x5.cz/inventario/models/rules"
)

const (
	DocumentReferenceTitleMaxRunes = 255
	// Each byte of a four-byte UTF-8 rune can become a percent escape.
	documentReferenceMaxURIBytes = IntakeSourceURLMaxLength * utf8.UTFMax * 3
)

var paperlessDocumentPath = regexp.MustCompile(`^(.*?/documents/)([0-9]+)(?:/.*)?$`)

// DocumentReference is a group-owned URL. Inventario shows it without
// fetching the remote document.
//
//ptah:schema:table name="document_references"
//ptah:schema:rls:enable table="document_references"
//ptah:schema:rls:policy name="document_reference_isolation" table="document_references" for="ALL" to="inventario_app" using="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND group_id = get_current_group_id() AND get_current_group_id() IS NOT NULL AND get_current_group_id() != ''" with_check="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND group_id = get_current_group_id() AND get_current_group_id() IS NOT NULL AND get_current_group_id() != ''"
//ptah:schema:rls:policy name="document_reference_background_worker_access" table="document_references" for="ALL" to="inventario_background_worker" using="true" with_check="true"
type DocumentReference struct {
	//ptah:embedded mode="inline"
	TenantGroupAwareEntityID

	//ptah:schema:field name="url" type="TEXT" not_null="true"
	URL string `json:"url" db:"url"`

	//ptah:schema:field name="url_key" type="TEXT" not_null="true"
	URLKey string `json:"-" db:"url_key" userinput:"false"`

	//ptah:schema:field name="title" type="TEXT" not_null="true"
	Title string `json:"title" db:"title"`

	//ptah:schema:field name="source_system" type="TEXT" not_null="true" default=""
	SourceSystem string `json:"source_system" db:"source_system" userinput:"false"`

	//ptah:schema:field name="source_name" type="TEXT" not_null="true" default=""
	SourceName string `json:"source_name" db:"source_name" userinput:"false"`

	//ptah:schema:field name="external_document_id" type="TEXT" not_null="true" default=""
	ExternalDocumentID string `json:"external_document_id" db:"external_document_id" userinput:"false"`

	//ptah:schema:field name="created_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	CreatedAt time.Time `json:"created_at" db:"created_at" userinput:"false"`

	//ptah:schema:field name="updated_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	UpdatedAt time.Time `json:"updated_at" db:"updated_at" userinput:"false"`
}

type DocumentReferenceIndexes struct {
	//ptah:schema:index name="idx_document_references_uuid" fields="uuid" unique="true" table="document_references"
	_ int

	//ptah:schema:index name="idx_document_references_group_url_key" fields="group_id,url_key" unique="true" table="document_references"
	_ int

	//ptah:schema:index name="idx_document_references_tenant_group" fields="tenant_id,group_id" table="document_references"
	_ int
}

func (*DocumentReference) Validate() error {
	return ErrMustUseValidateWithContext
}

func (r *DocumentReference) ValidateWithContext(ctx context.Context) error {
	if err := validation.ValidateStructWithContext(ctx, r, validation.Field(&r.TenantGroupAwareEntityID)); err != nil {
		return err
	}
	return r.ValidateFields(ctx)
}

func (r *DocumentReference) ValidateFields(ctx context.Context) error {
	return validation.ValidateStructWithContext(ctx, r,
		// Bound the bytes of the stored URI after escaping the member's address.
		validation.Field(&r.URL, rules.NotEmpty, validation.Length(1, documentReferenceMaxURIBytes), IntakeSourceURLRule),
		validation.Field(&r.Title, rules.NotEmpty, validation.RuneLength(1, DocumentReferenceTitleMaxRunes), referenceTextRule),
	)
}

var referenceTextRule = validation.By(func(value any) error {
	text, _ := value.(string)
	if !utf8.ValidString(text) || strings.ContainsRune(text, 0) {
		return errors.New("must contain valid UTF-8 text without NUL characters")
	}
	return nil
})

// NewDocumentReference normalizes a pasted URL and extracts Paperless
// metadata from the document path. Share addresses remain plain URLs.
func NewDocumentReference(ctx context.Context, address, title string) (*DocumentReference, error) {
	return normalizeDocumentReference(ctx, address, title, IntakeSourceURLMaxLength)
}

// RestoreDocumentReference accepts the escaped URI exported by a backup.
func RestoreDocumentReference(ctx context.Context, address, title string) (*DocumentReference, error) {
	return normalizeDocumentReference(ctx, address, title, documentReferenceMaxURIBytes)
}

func normalizeDocumentReference(ctx context.Context, address, title string, maxRunes int) (*DocumentReference, error) {
	address = strings.TrimSpace(address)
	if err := validation.Validate(address, rules.NotEmpty, validation.RuneLength(1, maxRunes), referenceTextRule, IntakeSourceURLRule); err != nil {
		return nil, validation.Errors{"url": err}
	}
	u, err := url.Parse(address)
	if err != nil {
		return nil, validation.Errors{"url": err}
	}
	u.Scheme = strings.ToLower(u.Scheme)
	u.Host = strings.ToLower(u.Host)
	u.Fragment, u.RawFragment = "", ""
	ref := &DocumentReference{Title: strings.TrimSpace(title)}
	defaultTitle := u.Host + u.Path
	if match := paperlessDocumentPath.FindStringSubmatch(u.EscapedPath()); match != nil {
		escaped := match[1] + match[2] + "/"
		u.Path, err = url.PathUnescape(escaped)
		if err != nil {
			return nil, validation.Errors{"url": err}
		}
		u.RawPath, u.RawQuery, u.ForceQuery = escaped, "", false
		ref.SourceSystem = "paperless-ngx"
		ref.SourceName = "Paperless-ngx"
		ref.ExternalDocumentID = match[2]
		defaultTitle = "Paperless-ngx document " + ref.ExternalDocumentID
	}
	u.RawQuery = escapeReferenceQuery(u.RawQuery)
	ref.URL = u.String()
	if ref.Title == "" {
		runes := []rune(defaultTitle)
		ref.Title = string(runes[:min(len(runes), DocumentReferenceTitleMaxRunes)])
	}
	if err := ref.ValidateFields(ctx); err != nil {
		return nil, err
	}
	return ref, nil
}

// IndexURL keys the canonical URL independently of its escaped length.
func (r *DocumentReference) IndexURL() string {
	sum := sha256.Sum256([]byte(r.URL))
	return hex.EncodeToString(sum[:])
}

// escapeReferenceQuery escapes raw Unicode bytes without changing query
// ordering or existing escapes. This keeps the canonical URI ASCII.
func escapeReferenceQuery(raw string) string {
	const hexDigits = "0123456789ABCDEF"
	var b strings.Builder
	b.Grow(len(raw))
	for i := range len(raw) {
		c := raw[i]
		if c > ' ' && c < 0x7f {
			b.WriteByte(c)
			continue
		}
		b.WriteByte('%')
		b.WriteByte(hexDigits[c>>4])
		b.WriteByte(hexDigits[c&0x0f])
	}
	return b.String()
}

const (
	DocumentReferenceEntityCommodity = "commodity"
	DocumentReferenceEntityDraft     = "draft"
)

// DocumentReferenceLink attaches a reference to one item. Links survive
// soft deletion and are removed when the item is purged.
//
//ptah:schema:table name="document_reference_links"
//ptah:schema:rls:enable table="document_reference_links"
//ptah:schema:rls:policy name="document_reference_link_isolation" table="document_reference_links" for="ALL" to="inventario_app" using="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND group_id = get_current_group_id() AND get_current_group_id() IS NOT NULL AND get_current_group_id() != ''" with_check="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND group_id = get_current_group_id() AND get_current_group_id() IS NOT NULL AND get_current_group_id() != ''"
//ptah:schema:rls:policy name="document_reference_link_background_worker_access" table="document_reference_links" for="ALL" to="inventario_background_worker" using="true" with_check="true"
type DocumentReferenceLink struct {
	//ptah:embedded mode="inline"
	TenantGroupAwareEntityID

	//ptah:schema:field name="reference_id" type="TEXT" not_null="true" foreign="document_references(id)" foreign_key_name="fk_document_reference_link_reference" on_delete="CASCADE"
	ReferenceID string `json:"reference_id" db:"reference_id" userinput:"false"`

	//ptah:schema:field name="entity_type" type="TEXT" not_null="true"
	EntityType string `json:"entity_type" db:"entity_type" userinput:"false"`

	//ptah:schema:field name="entity_id" type="TEXT" not_null="true"
	EntityID string `json:"entity_id" db:"entity_id" userinput:"false"`

	//ptah:schema:field name="created_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	CreatedAt time.Time `json:"created_at" db:"created_at" userinput:"false"`
}

type DocumentReferenceLinkIndexes struct {
	//ptah:schema:index name="idx_document_reference_links_uuid" fields="uuid" unique="true" table="document_reference_links"
	_ int

	//ptah:schema:index name="idx_document_reference_links_reference_entity" fields="reference_id,entity_type,entity_id" unique="true" table="document_reference_links"
	_ int

	//ptah:schema:index name="idx_document_reference_links_entity" fields="entity_type,entity_id" table="document_reference_links"
	_ int

	//ptah:schema:index name="idx_document_reference_links_tenant_group" fields="tenant_id,group_id" table="document_reference_links"
	_ int
}

func (*DocumentReferenceLink) Validate() error {
	return ErrMustUseValidateWithContext
}

func (l *DocumentReferenceLink) ValidateWithContext(ctx context.Context) error {
	return validation.ValidateStructWithContext(ctx, l,
		validation.Field(&l.TenantGroupAwareEntityID),
		validation.Field(&l.ReferenceID, rules.NotEmpty),
		validation.Field(&l.EntityType, validation.Required, validation.In(DocumentReferenceEntityCommodity, DocumentReferenceEntityDraft)),
		validation.Field(&l.EntityID, rules.NotEmpty),
	)
}
