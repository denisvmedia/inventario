package registry

import (
	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/models"
)

// TenantField is a column of the tenants table that
// TenantRegistry.UpdateFields writes. A write names only the columns it means
// to change, so a value the caller read earlier for any other column never
// reaches the row: an edit of the name or the domain cannot undo a
// suspension made since the edit read the tenant, and a status change cannot
// undo an edit.
//
// is_default and plan_id are not in the set: no tenant edit changes them.
type TenantField string

const (
	TenantFieldName             TenantField = "name"
	TenantFieldSlug             TenantField = "slug"
	TenantFieldDomain           TenantField = "domain"
	TenantFieldStatus           TenantField = "status"
	TenantFieldSettings         TenantField = "settings"
	TenantFieldRegistrationMode TenantField = "registration_mode"
)

// CheckTenantFieldsUpdate returns the error TenantRegistry.UpdateFields
// returns for a write that no backend accepts: a tenant without an ID, no
// field, a field outside the TenantField set, or an empty name, slug, status
// or registration mode among the fields to write.
func CheckTenantFieldsUpdate(tenant models.Tenant, fields []TenantField) error {
	if tenant.ID == "" {
		return errxtrace.Classify(ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}
	if len(fields) == 0 {
		return errxtrace.Classify(ErrFieldRequired, errx.Attrs("field_name", "Fields"))
	}
	for _, field := range fields {
		if err := checkTenantField(tenant, field); err != nil {
			return err
		}
	}
	return nil
}

func checkTenantField(tenant models.Tenant, field TenantField) error {
	var empty bool
	var name string
	switch field {
	case TenantFieldName:
		empty, name = tenant.Name == "", "Name"
	case TenantFieldSlug:
		empty, name = tenant.Slug == "", "Slug"
	case TenantFieldStatus:
		empty, name = tenant.Status == "", "Status"
	case TenantFieldRegistrationMode:
		empty, name = tenant.RegistrationMode == "", "RegistrationMode"
	case TenantFieldDomain, TenantFieldSettings:
	default:
		return errxtrace.Classify(ErrInvalidInput, errx.Attrs("tenant_field", string(field)))
	}
	if empty {
		return errxtrace.Classify(ErrFieldRequired, errx.Attrs("field_name", name))
	}
	return nil
}

// ApplyTenantFields copies the named fields of src to dst and leaves the
// other fields of dst as they are. It is the write of UpdateFields for a
// backend that keeps rows as structs; fields must have passed
// CheckTenantFieldsUpdate.
func ApplyTenantFields(dst *models.Tenant, src models.Tenant, fields []TenantField) {
	for _, field := range fields {
		switch field {
		case TenantFieldName:
			dst.Name = src.Name
		case TenantFieldSlug:
			dst.Slug = src.Slug
		case TenantFieldDomain:
			dst.Domain = src.Domain
		case TenantFieldStatus:
			dst.Status = src.Status
		case TenantFieldSettings:
			dst.Settings = src.Settings
		case TenantFieldRegistrationMode:
			dst.RegistrationMode = src.RegistrationMode
		}
	}
}
