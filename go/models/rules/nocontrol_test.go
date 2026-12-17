package rules_test

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models/rules"
)

func TestNoControlCharacters_AcceptsText(t *testing.T) {
	for _, tc := range []struct {
		name  string
		value any
	}{
		{name: "plain text", value: "Jane Doe"},
		{name: "letters outside ASCII", value: "Jiří Novák, Анна"},
		{name: "an emoji", value: "Jane 😀"},
		{name: "a format character", value: "a\u200bb"},
		{name: "the replacement character", value: "a\ufffdb"},
		{name: "an empty string", value: ""},
		{name: "a pointer to text", value: new("Jane")},
		{name: "a nil pointer", value: (*string)(nil)},
		{name: "a value that is not a string", value: 42},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(rules.NoControlCharacters.Validate(tc.value), qt.IsNil)
		})
	}
}

func TestNoControlCharacters_RefusesControlCharacters(t *testing.T) {
	for _, tc := range []struct {
		name  string
		value any
	}{
		{name: "a NUL", value: "a\x00b"},
		{name: "a tab", value: "a\tb"},
		{name: "a line feed", value: "a\nb"},
		{name: "a carriage return", value: "a\rb"},
		{name: "an escape", value: "\x1b[31m"},
		{name: "DEL", value: "a\x7fb"},
		{name: "a C1 control", value: "a\u0085b"},
		{name: "a pointer to text with a NUL", value: new("a\x00")},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(rules.NoControlCharacters.Validate(tc.value), qt.ErrorMatches, rules.ErrControlCharacter.Error())
		})
	}
}

func TestNoControlCharacters_RefusesInvalidUTF8(t *testing.T) {
	c := qt.New(t)
	c.Assert(rules.NoControlCharacters.Validate("a\xffb"), qt.ErrorMatches, rules.ErrInvalidUTF8.Error())
}
