package models_test

import (
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
)

func TestNewDocumentReference_Normalization(t *testing.T) {
	tests := []struct {
		name        string
		address     string
		title       string
		wantURL     string
		wantTitle   string
		wantPaperID string
	}{
		{
			name: "Paperless detail route", address: "HTTPS://Paperless.EXAMPLE.com/archive/documents/117/details/?tab=notes#page=2",
			wantURL: "https://paperless.example.com/archive/documents/117/", wantTitle: "Paperless-ngx document 117", wantPaperID: "117",
		},
		{
			name: "Paperless route without a slash", address: "https://Paperless.EXAMPLE.com/documents/117", title: "Invoice A",
			wantURL: "https://paperless.example.com/documents/117/", wantTitle: "Invoice A", wantPaperID: "117",
		},
		{
			name: "Paperless share route", address: "https://Paperless.EXAMPLE.com/share/example-slug?download=1#preview",
			wantURL: "https://paperless.example.com/share/example-slug?download=1", wantTitle: "paperless.example.com/share/example-slug",
		},
		{
			name: "other URL", address: "https://EXAMPLE.com/Manuals/Product.pdf?a=b&c=d#page=4",
			wantURL: "https://example.com/Manuals/Product.pdf?a=b&c=d", wantTitle: "example.com/Manuals/Product.pdf",
		},
		{
			name: "encoded path and query", address: "https://example.com/Info/a%2Fb?q=čaj+tea&sort=%2b#heading",
			wantURL: "https://example.com/Info/a%2Fb?q=%C4%8Daj+tea&sort=%2b", wantTitle: "example.com/Info/a/b",
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			ref, err := models.NewDocumentReference(c.Context(), tt.address, tt.title)
			c.Assert(err, qt.IsNil)
			c.Check(ref.URL, qt.Equals, tt.wantURL)
			c.Check(ref.Title, qt.Equals, tt.wantTitle)
			c.Check(ref.ExternalDocumentID, qt.Equals, tt.wantPaperID)
			if tt.wantPaperID != "" {
				c.Check(ref.SourceName, qt.Equals, "Paperless-ngx")
				c.Check(ref.SourceSystem, qt.Equals, "paperless-ngx")
			} else {
				c.Check(ref.SourceSystem, qt.Equals, "")
				c.Check(ref.SourceName, qt.Equals, "")
			}
		})
	}
}

func TestDocumentReferencePreservesLongUnicodeURL(t *testing.T) {
	c := qt.New(t)
	ref, err := models.NewDocumentReference(c.Context(), "https://example.com/"+strings.Repeat("č", 900), "Manual")
	c.Assert(err, qt.IsNil)
	c.Check(len(ref.URL) > 2048, qt.IsTrue)
	restored, err := models.RestoreDocumentReference(c.Context(), ref.URL, ref.Title)
	c.Assert(err, qt.IsNil)
	c.Check(restored.URL, qt.Equals, ref.URL)
}

func TestNewDocumentReference_Validation(t *testing.T) {
	tests := []struct {
		name    string
		address string
		title   string
		field   string
	}{
		{name: "missing", field: "url"},
		{name: "relative", address: "/documents/117/", field: "url"},
		{name: "credentials", address: "https://example:password@example.com/file", field: "url"},
		{name: "invalid scheme", address: "file:///tmp/invoice.pdf", field: "url"},
		{name: "overlong URL", address: "https://example.com/" + strings.Repeat("x", 2048), field: "url"},
		{name: "overlong title", address: "https://example.com/file", title: strings.Repeat("č", 256), field: "title"},
		{name: "NUL in title", address: "https://example.com/file", title: "broken\x00title", field: "title"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			_, err := models.NewDocumentReference(c.Context(), tt.address, tt.title)
			c.Assert(err, qt.ErrorMatches, "^"+tt.field+":.*")
		})
	}
}
