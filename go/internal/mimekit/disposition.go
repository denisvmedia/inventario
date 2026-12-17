package mimekit

import (
	"mime"
	"path"
	"strings"
	"unicode"

	"golang.org/x/text/unicode/norm"
)

// FormatContentDisposition formats a Content-Disposition header that asks the
// browser to download the file under filename.
func FormatContentDisposition(filename string) string {
	return formatDisposition("attachment", filename)
}

// FormatInlineContentDisposition formats a Content-Disposition header that
// asks the browser to render the file inline (for viewing in a new tab,
// #1962) rather than download it. Callers MUST gate this on IsInlineSafe —
// it is never correct to emit inline for active content (HTML / SVG).
func FormatInlineContentDisposition(filename string) string {
	return formatDisposition("inline", filename)
}

// formatDisposition formats a Content-Disposition header of the given kind. A
// name that needs RFC 5987 encoding (any character outside printable ASCII)
// is sent as filename*, preceded by an ASCII filename for the clients that do
// not read filename*, such as curl -OJ (RFC 6266, section 4.3 and appendix
// D). Clients that read filename* use it and ignore the fallback.
func formatDisposition(kind, filename string) string {
	encoded := mime.FormatMediaType(kind, map[string]string{"filename": filename})
	extended, ok := strings.CutPrefix(encoded, kind+"; filename*=")
	if !ok {
		return encoded
	}
	fallback := mime.FormatMediaType(kind, map[string]string{"filename": asciiFilename(filename)})
	return fallback + "; filename*=" + extended
}

// asciiFilename turns a file name into a printable ASCII one for the filename
// parameter: Cyrillic letters are transliterated, accents are dropped from
// Latin letters, and every other run of characters that cannot be written
// becomes one underscore. Quotes, backslashes and percent signs are replaced
// too, since some clients unescape them, and so are semicolons, which a client
// that splits the header on them would misread. A name with no letter or
// digit left becomes "download" with the extension kept, so the result is
// never empty.
func asciiFilename(name string) string {
	var b strings.Builder
	replaced := false
	writeReplacement := func() {
		if !replaced {
			b.WriteByte('_')
			replaced = true
		}
	}
	for _, r := range name {
		if latin, ok := cyrillicToLatin(r); ok {
			b.WriteString(latin)
			replaced = false
			continue
		}
		if isSafeASCII(r) {
			b.WriteRune(r)
			replaced = false
			continue
		}
		// é decomposes to e and a combining accent; keep the e.
		wrote := false
		for _, part := range norm.NFD.String(string(r)) {
			if isSafeASCII(part) {
				b.WriteRune(part)
				wrote = true
			}
		}
		if wrote {
			replaced = false
		} else if !unicode.Is(unicode.Mn, r) {
			writeReplacement()
		}
	}

	out := b.String()
	ext := path.Ext(out)
	stem := strings.Trim(strings.TrimSuffix(out, ext), "_ ")
	if !strings.ContainsFunc(stem, isASCIIAlnum) {
		stem = "download"
	}
	if !strings.ContainsFunc(ext, isASCIIAlnum) {
		ext = ""
	}
	return stem + ext
}

func isSafeASCII(r rune) bool {
	return r >= 0x20 && r < 0x7F && !strings.ContainsRune(`"%;\`, r)
}

func isASCIIAlnum(r rune) bool {
	return r < unicode.MaxASCII && (unicode.IsLetter(r) || unicode.IsDigit(r))
}

// cyrillicLatin maps the lowercase letters of the Russian, Ukrainian and
// Belarusian alphabets to Latin letters. The hard and soft signs map to
// nothing.
var cyrillicLatin = map[rune]string{
	'а': "a", 'б': "b", 'в': "v", 'г': "g", 'д': "d", 'е': "e", 'ё': "yo",
	'ж': "zh", 'з': "z", 'и': "i", 'й': "y", 'к': "k", 'л': "l", 'м': "m",
	'н': "n", 'о': "o", 'п': "p", 'р': "r", 'с': "s", 'т': "t", 'у': "u",
	'ф': "f", 'х': "kh", 'ц': "ts", 'ч': "ch", 'ш': "sh", 'щ': "shch",
	'ъ': "", 'ы': "y", 'ь': "", 'э': "e", 'ю': "yu", 'я': "ya",
	'є': "ye", 'і': "i", 'ї': "yi", 'ґ': "g", 'ў': "u",
}

// cyrillicToLatin transliterates one Cyrillic letter, keeping an uppercase
// letter's first Latin letter uppercase.
func cyrillicToLatin(r rune) (string, bool) {
	lower := unicode.ToLower(r)
	latin, ok := cyrillicLatin[lower]
	if !ok || lower == r || latin == "" {
		return latin, ok
	}
	return strings.ToUpper(latin[:1]) + latin[1:], true
}
