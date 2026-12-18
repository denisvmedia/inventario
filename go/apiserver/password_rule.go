package apiserver

import (
	"errors"
	"net/http"

	"github.com/jellydator/validation"
)

// passwordRuleError answers a new password that models.ValidatePassword
// refused with a 400 JSON:API error. Its code is the code of the rule the
// password breaks (models.PasswordTooShortCode, PasswordTooLongCode,
// PasswordCommonCode, PasswordPersonalCode or PasswordPatternCode), and its
// error is a field error on field with the same code, so a client shows the
// reason next to the password field in its own words. The other refusals of
// the endpoints that set a password stay plain text.
func passwordRuleError(w http.ResponseWriter, r *http.Request, field string, err error) {
	code := ""
	if verr, ok := errors.AsType[validation.Error](err); ok {
		code = verr.Code()
	}
	_ = codedBadRequestError(w, r, validation.Errors{field: err}, code)
}
