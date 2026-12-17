package mimekit_test

import (
	"mime"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/internal/mimekit"
)

func TestIsImage(t *testing.T) {
	c := qt.New(t)

	c.Assert(mimekit.IsImage("image/png"), qt.IsTrue)
	c.Assert(mimekit.IsImage("image/jpeg"), qt.IsTrue)
	c.Assert(mimekit.IsImage("application/pdf"), qt.IsFalse)
	c.Assert(mimekit.IsImage("text/plain"), qt.IsFalse)
}

func TestIsDoc(t *testing.T) {
	c := qt.New(t)

	c.Assert(mimekit.IsDoc("application/pdf"), qt.IsTrue)
	c.Assert(mimekit.IsDoc("image/jpeg"), qt.IsTrue)
	c.Assert(mimekit.IsDoc("text/plain"), qt.IsFalse)
}

func TestIsInlineSafe(t *testing.T) {
	c := qt.New(t)

	// Renderable, non-active content → safe to serve inline.
	c.Assert(mimekit.IsInlineSafe("image/png"), qt.IsTrue)
	c.Assert(mimekit.IsInlineSafe("image/jpeg"), qt.IsTrue)
	c.Assert(mimekit.IsInlineSafe("image/gif"), qt.IsTrue)
	c.Assert(mimekit.IsInlineSafe("image/webp"), qt.IsTrue)
	c.Assert(mimekit.IsInlineSafe("application/pdf"), qt.IsTrue)
	c.Assert(mimekit.IsInlineSafe("text/plain"), qt.IsTrue)

	// Active content MUST NOT be inline-able — it would execute in our
	// origin (stored-XSS). These are the security-critical assertions.
	c.Assert(mimekit.IsInlineSafe("text/html"), qt.IsFalse)
	c.Assert(mimekit.IsInlineSafe("image/svg+xml"), qt.IsFalse)
	c.Assert(mimekit.IsInlineSafe("application/xhtml+xml"), qt.IsFalse)

	// Opaque / binary types fall back to download.
	c.Assert(mimekit.IsInlineSafe("application/zip"), qt.IsFalse)
	c.Assert(mimekit.IsInlineSafe("application/octet-stream"), qt.IsFalse)
	c.Assert(mimekit.IsInlineSafe(""), qt.IsFalse)

	// Normalisation: parameters are stripped and case is folded, so a
	// stored value with a charset or odd casing still resolves correctly.
	c.Assert(mimekit.IsInlineSafe("text/plain; charset=utf-8"), qt.IsTrue)
	c.Assert(mimekit.IsInlineSafe("IMAGE/PNG"), qt.IsTrue)
	c.Assert(mimekit.IsInlineSafe("application/pdf; qs=0.001"), qt.IsTrue)
	// Active content stays excluded even with parameters.
	c.Assert(mimekit.IsInlineSafe("text/html; charset=utf-8"), qt.IsFalse)
	c.Assert(mimekit.IsInlineSafe("image/svg+xml; charset=utf-8"), qt.IsFalse)
}

func TestExtensionByMime(t *testing.T) {
	c := qt.New(t)

	c.Assert(mimekit.ExtensionByMime("image/png"), qt.Equals, ".png")
	c.Assert(mimekit.ExtensionByMime("image/jpeg"), qt.Equals, ".jpg")
	c.Assert(mimekit.ExtensionByMime("application/pdf"), qt.Equals, ".pdf")
	c.Assert(mimekit.ExtensionByMime("text/plain"), qt.Equals, ".txt")
	c.Assert(mimekit.ExtensionByMime("application/unknown"), qt.Equals, ".unknown")
}

func TestImageContentTypes(t *testing.T) {
	c := qt.New(t)

	expected := []string{"image/gif", "image/jpeg", "image/png", "image/webp"}
	c.Assert(mimekit.ImageContentTypes(), qt.DeepEquals, expected)
}

func TestDocContentTypes(t *testing.T) {
	c := qt.New(t)

	expected := []string{"image/gif", "image/jpeg", "image/png", "image/webp", "application/pdf"}
	c.Assert(mimekit.DocContentTypes(), qt.DeepEquals, expected)
}

func TestXMLContentTypes(t *testing.T) {
	c := qt.New(t)

	expected := []string{"application/xml", "text/xml"}
	c.Assert(mimekit.XMLContentTypes(), qt.DeepEquals, expected)
}

func TestFormatContentDisposition(t *testing.T) {
	testCases := []struct {
		name     string
		filename string
		expected string
	}{
		// Normal filenames
		{"Simple", "filename.txt", `attachment; filename=filename.txt`},
		{"With spaces", "my document.pdf", `attachment; filename="my document.pdf"`},
		{"With numbers", "report_2023.xlsx", `attachment; filename=report_2023.xlsx`},

		// Exotic filenames: filename* carries the name, and an ASCII
		// filename comes first for the clients that do not read filename*.
		{"Unicode characters", "résumé.pdf", `attachment; filename=resume.pdf; filename*=utf-8''r%C3%A9sum%C3%A9.pdf`},
		{"Czech", "Chata Úštěk.inb", `attachment; filename="Chata Ustek.inb"; filename*=utf-8''Chata%20%C3%9A%C5%A1t%C4%9Bk.inb`},
		{"Cyrillic", "Семья ёлка.inb", `attachment; filename="Semya yolka.inb"; filename*=utf-8''%D0%A1%D0%B5%D0%BC%D1%8C%D1%8F%20%D1%91%D0%BB%D0%BA%D0%B0.inb`},
		{"Cyrillic backup name", "inventario-дача-full-group-backup-2026-12-17-0841.inb", `attachment; filename=inventario-dacha-full-group-backup-2026-12-17-0841.inb; filename*=utf-8''inventario-%D0%B4%D0%B0%D1%87%D0%B0-full-group-backup-2026-12-17-0841.inb`},
		{"Emojis", "😀document.txt", `attachment; filename=document.txt; filename*=utf-8''%F0%9F%98%80document.txt`},
		{"Only emoji", "😀😀😀", `attachment; filename=download; filename*=utf-8''%F0%9F%98%80%F0%9F%98%80%F0%9F%98%80`},
		{"Chinese characters", "文件.doc", `attachment; filename=download.doc; filename*=utf-8''%E6%96%87%E4%BB%B6.doc`},
		{"Arabic characters", "ملف.pdf", `attachment; filename=download.pdf; filename*=utf-8''%D9%85%D9%84%D9%81.pdf`},
		{"Mixed scripts", "file名称.txt", `attachment; filename=file.txt; filename*=utf-8''file%E5%90%8D%E7%A7%B0.txt`},

		// Potentially problematic filenames
		{"With quotes", `"quoted".pdf`, `attachment; filename="\"quoted\".pdf"`},
		{"Backslashes", `back\\slash.txt`, `attachment; filename="back\\\\slash.txt"`},
		{"Path traversal attempt", "../../../etc/passwd", `attachment; filename="../../../etc/passwd"`},
		{"With newlines", "new\nline.txt", `attachment; filename=new_line.txt; filename*=utf-8''new%0Aline.txt`},
		{"With tabs", "tab\tchar.txt", `attachment; filename="tab	char.txt"`},
		{"Very long", "a" + strings.Repeat("b", 100) + ".txt", `attachment; filename=a` + strings.Repeat("b", 100) + `.txt`},
		{"With control chars", "control\u0001char.txt", `attachment; filename=control_char.txt; filename*=utf-8''control%01char.txt`},
		{"Quotes around Cyrillic", `"Дом".pdf`, `attachment; filename=Dom.pdf; filename*=utf-8''%22%D0%94%D0%BE%D0%BC%22.pdf`},
		{"Percent sign", "100% дом.txt", `attachment; filename="100_ dom.txt"; filename*=utf-8''100%25%20%D0%B4%D0%BE%D0%BC.txt`},
		{"HTML injection attempt", "<script>alert('xss')</script>.txt", `attachment; filename="<script>alert('xss')</script>.txt"`},
		{"Empty filename", "", `attachment; filename=""`},
		{"Only extension", ".config", `attachment; filename=.config`},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)

			c.Assert(mimekit.FormatContentDisposition(tc.filename), qt.Equals, tc.expected)
		})
	}
}

func TestFormatInlineContentDisposition(t *testing.T) {
	testCases := []struct {
		name     string
		filename string
		expected string
	}{
		{"Simple", "photo.jpg", `inline; filename=photo.jpg`},
		{"With spaces", "my document.pdf", `inline; filename="my document.pdf"`},
		{"Unicode characters", "résumé.pdf", `inline; filename=resume.pdf; filename*=utf-8''r%C3%A9sum%C3%A9.pdf`},
		{"Empty filename", "", `inline; filename=""`},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)

			c.Assert(mimekit.FormatInlineContentDisposition(tc.filename), qt.Equals, tc.expected)
		})
	}
}

// TestFormatContentDisposition_HeaderSafety checks that whatever the name, the
// header has no control character a client could read as the end of the
// header, and that its plain filename is printable ASCII without quotes,
// semicolons, backslashes or percent signs of its own.
func TestFormatContentDisposition_HeaderSafety(t *testing.T) {
	names := []string{
		"a\r\nSet-Cookie: x=1 ж.txt",
		"\"; filename*=utf-8''evil.exe ж",
		`back\slash é.txt`,
		"\x00nul é.txt",
		"%22%0D%0A é.txt",
		"😀",
	}
	c := qt.New(t)
	for _, name := range names {
		for _, header := range []string{mimekit.FormatContentDisposition(name), mimekit.FormatInlineContentDisposition(name)} {
			c.Assert(strings.ContainsFunc(header, func(r rune) bool { return r < 0x20 || r >= 0x7F }), qt.IsFalse,
				qt.Commentf("header: %q", header))
			_, params, err := mime.ParseMediaType(header)
			c.Assert(err, qt.IsNil, qt.Commentf("header: %q", header))
			// ParseMediaType prefers filename* and decodes it to the name.
			c.Assert(params["filename"], qt.Equals, name, qt.Commentf("header: %q", header))

			// The fallback holds no semicolon, so a client that splits the
			// header on semicolons still finds filename* where it is.
			fallback, extended, found := strings.Cut(header, "; filename*=")
			c.Assert(found, qt.IsTrue, qt.Commentf("header: %q", header))
			c.Assert(extended, qt.Not(qt.Contains), ";")
			_, plain, err := mime.ParseMediaType(fallback)
			c.Assert(err, qt.IsNil, qt.Commentf("fallback: %q", fallback))
			c.Assert(plain["filename"], qt.Not(qt.Equals), "")
			c.Assert(strings.ContainsAny(plain["filename"], "\";\\%"), qt.IsFalse, qt.Commentf("fallback: %q", fallback))
		}
	}
}
