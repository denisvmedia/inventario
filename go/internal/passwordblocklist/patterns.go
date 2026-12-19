package passwordblocklist

import (
	"slices"
	"strings"
)

// latinRussianKeys pairs the characters of a US QWERTY keyboard with the
// Russian ЙЦУКЕН letters on the same keys. The pairs cover every key that
// carries a Russian letter, including [ ] ; ' , . and `, and the shifted
// forms of those seven (a password is compared in lower case, so Х typed on
// the wrong layout arrives as {).
var latinRussianKeys = [][2]string{
	{"qwertyuiop[]asdfghjkl;'zxcvbnm,.`", "йцукенгшщзхъфывапролджэячсмитьбюё"},
	{"{}:\"<>~", "хъжэбюё"},
}

// toRussian and toLatin map a character to the one on the same key of the
// other layout. Only the unshifted keys map back, so х becomes [ rather
// than {.
var toRussian, toLatin = layoutMaps()

func layoutMaps() (toRussian, toLatin map[rune]rune) {
	toRussian, toLatin = map[rune]rune{}, map[rune]rune{}
	for i, pair := range latinRussianKeys {
		latin, russian := []rune(pair[0]), []rune(pair[1])
		for j := range min(len(latin), len(russian)) {
			toRussian[latin[j]] = russian[j]
			if i == 0 {
				toLatin[russian[j]] = latin[j]
			}
		}
	}
	return toRussian, toLatin
}

// otherLayout returns s as typed on the other keyboard layout: a key of the
// US layout becomes the Russian letter on it, a Russian letter becomes the
// US character on its key, and anything else stays. gfhjkm becomes пароль
// and пароль becomes gfhjkm.
func otherLayout(s string) string {
	return strings.Map(func(r rune) rune {
		if ru, ok := toRussian[r]; ok {
			return ru
		}
		if la, ok := toLatin[r]; ok {
			return la
		}
		return r
	}, s)
}

// czechNumberRowKeys are the characters the number row of a Czech QWERTZ
// keyboard types without Shift, in the order of the digits 1234567890 on
// the same keys.
const czechNumberRowKeys = "+ěščřžýáíé"

// czechDigits maps a character of the Czech number row to the digit on its
// key.
var czechDigits = func() map[rune]rune {
	m := map[rune]rune{}
	for i, r := range []rune(czechNumberRowKeys) {
		m[r] = rune("1234567890"[i])
	}
	return m
}()

// czechLayout returns s as typed on a Czech QWERTZ layout by someone who
// meant the US one, or the other way round: y and z swapped, and the number
// row read as digits.
func czechLayout(s string) string {
	return strings.Map(func(r rune) rune {
		switch r {
		case 'y':
			return 'z'
		case 'z':
			return 'y'
		}
		if d, ok := czechDigits[r]; ok {
			return d
		}
		return r
	}, s)
}

// czechNumberRow returns s with only the number row read as digits, as
// typed by someone who uses the Czech layout and types digits without
// Shift: heslo+ěš becomes heslo123.
func czechNumberRow(s string) string {
	return strings.Map(func(r rune) rune {
		if d, ok := czechDigits[r]; ok {
			return d
		}
		return r
	}, s)
}

// keyboardRuns are the keys of each layout in reading order, lower case:
// the rows one after another, so a run along the keys may continue from the
// end of one row onto the next. The US layout is listed with and without
// Shift, so !@#$%^&* is a run too. Each layout is also listed backward.
var keyboardRuns = withReversed([][]rune{
	[]rune("`1234567890-=" + "qwertyuiop[]\\" + "asdfghjkl;'" + "zxcvbnm,./"),
	[]rune("~!@#$%^&*()_+" + "qwertyuiop{}|" + "asdfghjkl:\"" + "zxcvbnm<>?"),
	[]rune("ё1234567890-=" + "йцукенгшщзхъ\\" + "фывапролджэ" + "ячсмитьбю."),
	[]rune(";+ěščřžýáíé=" + "qwertzuiopú)" + "asdfghjklů§" + "yxcvbnm,.-"),
})

func withReversed(runs [][]rune) [][]rune {
	out := make([][]rune, 0, 2*len(runs))
	out = append(out, runs...)
	for _, run := range runs {
		reversed := slices.Clone(run)
		slices.Reverse(reversed)
		out = append(out, reversed)
	}
	return out
}

// isPattern reports whether s, normalized, is one character or group of
// characters repeated to fill it, a straight sequence of code points, or a
// run along the keys of a keyboard.
func isPattern(s string) bool {
	r := []rune(s)
	return isRepeated(r) || isSequence(r) || isKeyboardRun(r)
}

// isRepeated reports whether r is a group of one or more runes repeated at
// least twice and nothing else: aaaaaaaa, abababab, 123123123,
// passwordpassword.
func isRepeated(r []rune) bool {
	n := len(r)
	for size := 1; size <= n/2; size++ {
		if n%size != 0 {
			continue
		}
		repeated := true
		for i := size; i < n; i++ {
			if r[i] != r[i-size] {
				repeated = false
				break
			}
		}
		if repeated {
			return true
		}
	}
	return false
}

// isSequence reports whether r has at least minPatternRunes runes and each
// rune is the code point after the one before it, or each the code point
// before it: abcdefgh, 98765432, абвгдежз.
func isSequence(r []rune) bool {
	if len(r) < minPatternRunes {
		return false
	}
	step := r[1] - r[0]
	if step != 1 && step != -1 {
		return false
	}
	for i := 2; i < len(r); i++ {
		if r[i]-r[i-1] != step {
			return false
		}
	}
	return true
}

// isKeyboardRun reports whether r has at least minPatternRunes runes and
// appears as it is in the keys of a layout, forward or backward: qwertyui,
// asdfghjk, poiuytre, йцукенгш.
func isKeyboardRun(r []rune) bool {
	if len(r) < minPatternRunes {
		return false
	}
	for _, run := range keyboardRuns {
		if containsRunes(run, r) {
			return true
		}
	}
	return false
}

// containsRunes reports whether sub appears in s.
func containsRunes(s, sub []rune) bool {
	for i := 0; i+len(sub) <= len(s); i++ {
		if slices.Equal(s[i:i+len(sub)], sub) {
			return true
		}
	}
	return false
}
