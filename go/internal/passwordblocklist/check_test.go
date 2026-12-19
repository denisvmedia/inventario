package passwordblocklist_test

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/internal/passwordblocklist"
)

func TestCheck_RefusesCommonPasswords(t *testing.T) {
	cases := map[string]string{
		"on the list":                       "password",
		"in another case":                   "PassWord",
		"with digits added":                 "Password123",
		"with digits and a symbol added":    "Summer2024!",
		"a name with a year added":          "Masha1990!",
		"with symbols on both ends":         "!!monkey!!",
		"a core that is a short entry":      "1234admin5678",
		"Russian on the list":               "Пароль2024",
		"Russian typed on the US layout":    "gfhjkm2024",
		"English typed on Russian layout":   "зфыыцщкв",
		"another one typed on US layout":    "ghbdtn!!",
		"Czech on the list with digits":     "heslo123",
		"Czech with diacritics":             "Kočička1",
		"Czech QWERTZ with y and z swapped": "qwertz12",
		"composed and decomposed alike":     "He\u0301slo123",
		"Czech number row without Shift":    "heslo+ěš",
		"the core of a Czech variant":       "monkey+ěščřžýá",
		"a fullwidth letter":                "Ｐassword123",
		"all fullwidth":                     "ｐａｓｓｗｏｒｄ",
		"a zero-width space inside":         "pa\u200bssword",
		"a soft hyphen inside":              "pass\u00adword1",
		"a Russian row, as the US one":      "ывапролджэ",
		"the Czech number row as digits":    "+ěščřžýá",
	}
	for name, password := range cases {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(passwordblocklist.Check(password, "", ""), qt.Equals, passwordblocklist.Common)
		})
	}
}

func TestCheck_RefusesPersonalPasswords(t *testing.T) {
	const email = "jana.novakova+shop@example.cz"
	const name = "Jana Nováková-Svobodová"
	cases := map[string]string{
		"the service name":                    "Inventario",
		"the service name with digits":        "inventario2024!",
		"the email address":                   "Jana.Novakova+shop@example.cz",
		"the local part":                      "jana.novakova+shop",
		"a part of the local part":            "Novakova1990",
		"the name":                            "Jana Nováková-Svobodová",
		"the name without spaces":             "JanaNováková-Svobodová",
		"a word of the name":                  "Svobodová!!",
		"a word of the name without accents":  "svobodova2000",
		"a word of the name on the RU layout": "ымщищвщмф12",
	}
	for desc, password := range cases {
		t.Run(desc, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(passwordblocklist.Check(password, email, name), qt.Equals, passwordblocklist.Personal)
		})
	}
}

func TestCheck_RefusesTheLocalPartWithoutSeparators(t *testing.T) {
	c := qt.New(t)
	// The core jananovakova is the local part jana.novakova without the dot.
	c.Assert(passwordblocklist.Check("janaNovakova1", "jana.novakova@example.cz", ""), qt.Equals, passwordblocklist.Personal)
}

func TestCheck_RefusesPatterns(t *testing.T) {
	cases := map[string]string{
		"one character repeated":       "zzzzzzzzzzzzz",
		"a pair repeated":              "kxkxkxkxkx",
		"digits repeated":              "905905905",
		"a word repeated":              "kangarookangaroo",
		"a rising sequence":            "bcdefghi",
		"a falling sequence":           "ponmlkji",
		"a Russian sequence":           "абвгдежз",
		"a row of keys":                "l;'zxcvb",
		"a row of keys backward":       "oiuytrew",
		"a run across two rows":        "iop[]\\asd",
		"a Russian row of keys":        "щзхъ\\фыва",
		"a Czech row of keys":          "rtzuiopú",
		"shifted digits":               "@#$%^&*(",
		"a core that is a row of keys": "!!щзхъ\\фыва!!",
		"a core that is a sequence":    "77klmnop77",
		"a core that repeats":          "!!kxnkxn!!",
	}
	for desc, password := range cases {
		t.Run(desc, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(passwordblocklist.Check(password, "", ""), qt.Equals, passwordblocklist.Pattern)
		})
	}
}

func TestCheck_AcceptsOtherPasswords(t *testing.T) {
	cases := map[string]string{
		"a passphrase":                  "correct horse battery staple",
		"random characters":             "k8#Lq2!xZ9@p",
		"a Russian passphrase":          "длинный пароль из простых слов",
		"a Czech passphrase":            "žluťoučký kůň úpěl",
		"a word with a letter between":  "monkey7a",
		"a short sequence inside":       "abc-Tulip-Zebra",
		"a name of another account":     "Svobodová!!",
		"a sequence that skips":         "acegikmo",
		"a group that does not fill it": "abcabcab",
	}
	for desc, password := range cases {
		t.Run(desc, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(passwordblocklist.Check(password, "petr@example.com", "Petr Dvořák"), qt.Equals, passwordblocklist.Accepted)
		})
	}
}

func TestCheck_CommonComesBeforePersonalAndPattern(t *testing.T) {
	c := qt.New(t)
	// qwertyuiop is on the list, is a row of keys, and is the name.
	c.Assert(passwordblocklist.Check("qwertyuiop", "", "Qwertyuiop"), qt.Equals, passwordblocklist.Common)
}

func TestCheck_PersonalComesBeforePattern(t *testing.T) {
	c := qt.New(t)
	// kxnkxnkxn repeats a group, and it is the local part of the email.
	c.Assert(passwordblocklist.Check("kxnkxnkxn", "kxnkxnkxn@example.com", ""), qt.Equals, passwordblocklist.Personal)
}

func TestCheck_ComparesACoreOfFourCharactersOrMore(t *testing.T) {
	cases := map[string]struct {
		password string
		want     passwordblocklist.Reason
	}{
		// Each of these cores is on the list, is a context word or is a
		// pattern, but has fewer than four characters.
		"one listed letter":        {"84#x92!7", passwordblocklist.Accepted},
		"two listed letters":       {"12ab34!!", passwordblocklist.Accepted},
		"three listed letters":     {"2024cat!!", passwordblocklist.Accepted},
		"a three-letter name word": {"1990Eva!!", passwordblocklist.Accepted},
		"a three-letter sequence":  {"31415926wxy", passwordblocklist.Accepted},
		// The whole password is compared at any length of its core.
		"a listed whole password": {"12345abc", passwordblocklist.Common},
		"four listed letters":     {"2024love!!", passwordblocklist.Common},
		"a four-letter name word": {"1990Olda!!", passwordblocklist.Personal},
		"a four-letter sequence":  {"31415926klmn", passwordblocklist.Pattern},
		"a four-key row":          {"!!dfgh!!", passwordblocklist.Pattern},
	}
	for desc, tc := range cases {
		t.Run(desc, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(passwordblocklist.Check(tc.password, "olda@example.com", "Olda Eva"), qt.Equals, tc.want)
		})
	}
}

func TestNormalize(t *testing.T) {
	c := qt.New(t)
	c.Assert(passwordblocklist.Normalize("He\u0301SLO"), qt.Equals, "héslo")
	c.Assert(passwordblocklist.Normalize("ПАРОЛЬ"), qt.Equals, "пароль")
	c.Assert(passwordblocklist.Normalize("ＰＡＳＳ"), qt.Equals, "pass")
	c.Assert(passwordblocklist.Normalize("pa\u200bss\u2060word\ufeff"), qt.Equals, "password")
}
