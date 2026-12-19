// Package passwordblocklist decides whether a new password is one that
// people commonly choose, one built from the account's own details, or a
// simple pattern. NIST SP 800-63B asks a verifier to refuse such passwords
// instead of asking for character classes; models.ValidatePassword turns the
// answer into a validation error.
//
// The password is compared as a whole and by its core, the password without
// the digits, symbols and spaces at its start and end, so Password123 and
// Summer2024! count as password and summer. The core is compared only when it
// has at least four characters: every single letter and many pairs are on the
// list, and 84#x92!7 must not count as x. Each of the two is also compared
// as typed on the other keyboard layout (US QWERTY and Russian ЙЦУКЕН, so
// gfhjkm counts as пароль), as typed on a Czech QWERTZ layout (y and z
// swapped, and the number row without Shift, +ěščřžýáíé, read as 1234567890),
// and without diacritics (heslíčko counts as heslicko). A variant is compared
// by its own core too, so monkey+ěščř counts as monkey12345 and as monkey.
//
// Before any of this the password goes through Normalize, which folds
// compatibility characters (a fullwidth Ｐ is P) and drops invisible format
// characters such as U+200B, so neither hides a listed password.
package passwordblocklist

import (
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"

	"golang.org/x/text/unicode/norm"
)

// Reason says why Check refuses a password.
type Reason int

const (
	// Accepted means Check found nothing against the password.
	Accepted Reason = iota
	// Common means the password, or its core, is on the list of common
	// passwords.
	Common
	// Personal means the password, or its core, is the service name, the
	// email address, the name, or a part of them.
	Personal
	// Pattern means the password, or its core, is one character or group of
	// characters repeated, a sequence such as abcdefgh, or a row of keys such
	// as qwertyui.
	Pattern
)

// serviceName is refused as a password for every account.
const serviceName = "inventario"

// minContextPartLetters is how many letters a part of an email address or a
// word of a name needs before a password equal to it is refused.
const minContextPartLetters = 3

// minCoreRunes is the shortest core Check compares, against the list, the
// context words and the patterns.
const minCoreRunes = 4

// minPatternRunes is the shortest sequence or row of keys the pattern rule
// refuses.
const minPatternRunes = 4

// Normalize returns s the way the rule compares it: without format
// characters (Unicode category Cf, such as U+200B ZERO WIDTH SPACE and the
// soft hyphen), in Unicode NFKC, then in lower case. The entries of the
// embedded list are in this form. It is for comparing only: the password a
// user sets is hashed and stored as typed. The work is linear in the length
// of s, which the length rule bounds before Check runs.
func Normalize(s string) string {
	s = strings.Map(func(r rune) rune {
		if unicode.Is(unicode.Cf, r) {
			return -1
		}
		return r
	}, s)
	return strings.ToLower(norm.NFKC.String(s))
}

// Check tells whether password may be used by the account with the given
// email address and name. Either may be empty. The first rule that applies
// wins, in the order Common, Personal, Pattern. The length rule is not part
// of it; models.ValidatePassword checks that first.
//
// The embedded list is read on the first call; the call is safe for
// concurrent use.
func Check(password, email, name string) Reason {
	p := Normalize(password)
	if p == "" {
		return Accepted
	}
	candidates := []string{p}
	c, hasCore := comparedCore(p)
	if hasCore {
		candidates = append(candidates, c)
	}
	var variants []string
	for _, cand := range candidates {
		for _, v := range []string{cand, otherLayout(cand), czechLayout(cand), czechNumberRow(cand), withoutDiacritics(cand)} {
			variants = append(variants, v)
			if vc, ok := comparedCore(v); ok {
				variants = append(variants, vc)
			}
		}
	}

	if slices.ContainsFunc(variants, inList) {
		return Common
	}
	words := contextWords(email, name)
	for _, v := range variants {
		if _, ok := words[v]; ok {
			return Personal
		}
	}
	if isPattern(p) || (hasCore && isPattern(c)) {
		return Pattern
	}
	return Accepted
}

// comparedCore returns the core of s, s without the runes that are not
// letters at its start and end (digits, symbols, punctuation and spaces),
// and whether Check compares it: only when it differs from s and has at
// least minCoreRunes runes.
func comparedCore(s string) (string, bool) {
	c := strings.TrimFunc(s, func(r rune) bool { return !unicode.IsLetter(r) })
	return c, c != s && utf8.RuneCountInString(c) >= minCoreRunes
}

// withoutDiacritics returns s without combining marks: heslíčko becomes
// heslicko, and й becomes и.
func withoutDiacritics(s string) string {
	d := norm.NFD.String(s)
	var b strings.Builder
	b.Grow(len(d))
	for _, r := range d {
		if !unicode.Is(unicode.Mn, r) {
			b.WriteRune(r)
		}
	}
	return norm.NFC.String(b.String())
}

// countLetters returns how many runes of s are letters.
func countLetters(s string) int {
	n := 0
	for _, r := range s {
		if unicode.IsLetter(r) {
			n++
		}
	}
	return n
}

// isLocalPartSeparator reports whether r separates the words of the local
// part of an email address, as in jana.novakova or jana_novakova+shop.
func isLocalPartSeparator(r rune) bool {
	return r == '.' || r == '_' || r == '-' || r == '+'
}

// contextWords returns what a password must not be for this account, each
// normalized and also without diacritics: the service name; the email
// address, its local part, the local part without . _ - +, and the parts of
// the local part split at those that have at least three letters; the name, the name without spaces, and
// each word of the name with at least three letters.
func contextWords(email, name string) map[string]struct{} {
	words := map[string]struct{}{}
	add := func(w string) {
		w = Normalize(strings.TrimSpace(w))
		if w == "" {
			return
		}
		words[w] = struct{}{}
		words[withoutDiacritics(w)] = struct{}{}
	}

	add(serviceName)

	if email = Normalize(strings.TrimSpace(email)); email != "" {
		add(email)
		local := email
		if at := strings.LastIndex(email, "@"); at >= 0 {
			local = email[:at]
		}
		add(local)
		add(strings.Map(func(r rune) rune {
			if isLocalPartSeparator(r) {
				return -1
			}
			return r
		}, local))
		for part := range strings.FieldsFuncSeq(local, isLocalPartSeparator) {
			if countLetters(part) >= minContextPartLetters {
				add(part)
			}
		}
	}

	if name = Normalize(strings.TrimSpace(name)); name != "" {
		add(name)
		add(strings.Join(strings.Fields(name), ""))
		for word := range strings.FieldsFuncSeq(name, func(r rune) bool {
			return !unicode.IsLetter(r) && !unicode.IsDigit(r) && !unicode.Is(unicode.Mn, r)
		}) {
			if countLetters(word) >= minContextPartLetters {
				add(word)
			}
		}
	}
	return words
}
