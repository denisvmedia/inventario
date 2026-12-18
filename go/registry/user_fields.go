package registry

import (
	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/models"
)

// UserField is a column of the users table that UserRegistry.UpdateFields
// writes. A write names only the columns it means to change, so a value the
// caller read earlier for any other column never reaches the row: a sign-in
// or a profile edit cannot undo an administrator's block, and a block cannot
// undo a password the owner set after the administrator's read.
//
// The account's owner changes the name, the password hash, the last sign-in,
// the profile photo and, through the group flows, the default group. An
// administrator changes the email, the active flag, and the name and the
// password hash too. tenant_id is not in the set: only UserTenantMover moves
// a user between tenants.
type UserField string

const (
	UserFieldName           UserField = "name"
	UserFieldPasswordHash   UserField = "password_hash"
	UserFieldLastLoginAt    UserField = "last_login_at"
	UserFieldDefaultGroupID UserField = "default_group_id"
	UserFieldAvatarPath     UserField = "avatar_path"
	UserFieldEmail          UserField = "email"
	// UserFieldIsActive writes is_active and clears
	// pending_email_verification, as models.User.SetActive does: an
	// administrator's decision on the account ends its wait for the email
	// confirmation.
	UserFieldIsActive UserField = "is_active"
)

// CheckUserFieldsUpdate returns the error UserRegistry.UpdateFields returns
// for a write that no backend accepts: a user without an ID or a tenant, no
// field, a field outside the UserField set, or an empty name, email or
// password hash among the fields to write.
func CheckUserFieldsUpdate(user models.User, fields []UserField) error {
	if user.ID == "" {
		return errxtrace.Classify(ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}
	if user.TenantID == "" {
		return errxtrace.Classify(ErrFieldRequired, errx.Attrs("field_name", "TenantID"))
	}
	if len(fields) == 0 {
		return errxtrace.Classify(ErrFieldRequired, errx.Attrs("field_name", "Fields"))
	}
	for _, field := range fields {
		switch field {
		case UserFieldName:
			if user.Name == "" {
				return errxtrace.Classify(ErrFieldRequired, errx.Attrs("field_name", "Name"))
			}
		case UserFieldPasswordHash:
			if user.PasswordHash == "" {
				return errxtrace.Classify(ErrFieldRequired, errx.Attrs("field_name", "PasswordHash"))
			}
		case UserFieldEmail:
			if user.Email == "" {
				return errxtrace.Classify(ErrFieldRequired, errx.Attrs("field_name", "Email"))
			}
		case UserFieldLastLoginAt, UserFieldDefaultGroupID, UserFieldAvatarPath, UserFieldIsActive:
		default:
			return errxtrace.Classify(ErrInvalidInput, errx.Attrs("user_field", string(field)))
		}
	}
	return nil
}

// ApplyUserFields copies the named fields of src to dst and leaves the other
// fields of dst as they are. It is the write of UpdateFields for a backend
// that keeps rows as structs; fields must have passed CheckUserFieldsUpdate.
func ApplyUserFields(dst *models.User, src models.User, fields []UserField) {
	for _, field := range fields {
		switch field {
		case UserFieldName:
			dst.Name = src.Name
		case UserFieldPasswordHash:
			dst.PasswordHash = src.PasswordHash
		case UserFieldLastLoginAt:
			dst.LastLoginAt = src.LastLoginAt
		case UserFieldDefaultGroupID:
			dst.DefaultGroupID = src.DefaultGroupID
		case UserFieldAvatarPath:
			dst.AvatarPath = src.AvatarPath
		case UserFieldEmail:
			dst.Email = src.Email
		case UserFieldIsActive:
			dst.SetActive(src.IsActive)
		}
	}
}
