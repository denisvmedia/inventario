package rules

import (
	"unicode"
	"unicode/utf8"

	"github.com/jellydator/validation"
)

var (
	// ErrControlCharacter is the error for text that holds a control
	// character.
	ErrControlCharacter = validation.NewError("validation_control_character", "must not contain control characters")
	// ErrInvalidUTF8 is the error for text that is not valid UTF-8.
	ErrInvalidUTF8 = validation.NewError("validation_invalid_utf8", "must be valid UTF-8 text")
)

// NoControlCharacters refuses a string that holds a control character
// (Unicode category Cc: U+0000 to U+001F and U+007F to U+009F, which includes
// tab and line breaks) or that is not valid UTF-8. It is meant for one-line
// text such as a person's name. PostgreSQL refuses to store NUL and invalid
// UTF-8 in text at all, so a field without this rule fails at the database
// instead of in validation.
//
// A nil pointer and a value that is not a string pass; combine the rule with
// NotEmpty or a type check where those matter.
var NoControlCharacters validation.Rule = noControlCharactersRule{}

type noControlCharactersRule struct{}

func (noControlCharactersRule) Validate(value any) error {
	value, isNil := validation.Indirect(value)
	if isNil {
		return nil
	}
	s, ok := value.(string)
	if !ok {
		return nil
	}
	if !utf8.ValidString(s) {
		return ErrInvalidUTF8
	}
	for _, r := range s {
		if unicode.IsControl(r) {
			return ErrControlCharacter
		}
	}
	return nil
}
