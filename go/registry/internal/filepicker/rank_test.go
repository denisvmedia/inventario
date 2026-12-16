package filepicker_test

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/internal/filepicker"
)

func TestRank(t *testing.T) {
	t.Parallel()
	c := qt.New(t)
	r := filepicker.New(registry.AttachmentQuery{Search: "receipt", TagLabels: map[string]string{"slip": "Receipt"}})
	// Repeated metadata matches do not stack, and a linked exact match
	// must beat even the strongest unattached prefix.
	files := []models.FileEntity{
		{Title: "Recepit"},
		{Title: "Kitchen receipt"},
		{Title: "Receipt copy"},
		{Title: "Renamed", File: &models.File{Path: "Receipt", Ext: ".pdf"}},
		{Title: "Scan", Description: "receipt", Tags: models.StringSlice{"receipt"}},
		{Title: "Picture", Tags: models.StringSlice{"slip"}},
		{Title: "Receipt"},
	}
	for i := range files {
		f := &files[i]
		f.ID = f.Title
		r.Add(f, f.Title == "Renamed", nil)
	}
	ids, total := r.Page(0, 20)
	c.Assert(total, qt.Equals, len(files))
	c.Assert(ids, qt.DeepEquals, []string{"Receipt", "Renamed", "Receipt copy", "Kitchen receipt", "Scan", "Picture", "Recepit"})
}

func TestFilename(t *testing.T) {
	t.Parallel()
	for _, tt := range []struct {
		filename, ext, search string
		want                  int
	}{
		{"Warranty", ".pdf", "waranty", 1},
		{"Warranty", ".pdf", "warrannty", 1},
		{"Warranty", ".pdf", "warrenty", 1},
		{"Warranty", ".pdf", "wraranty", 1},
		{"Warranty", ".pdf", "warrnati", 0},
		{"Фото", ".jpg", "фото.jpeg", 1},
		{"Kitchen receipt", ".jpg", "receipt.jpeg", 1},
		{"Kitchen receipt", ".jpg", ".jpeg", 1},
		{"Kitchen receipt", ".jpeg", "receipt.jpg", 1},
		{"Façade", ".jpg", "fac\u0327ade.JPG", 1},
		{"Číslo 4.v2.PDF", ".pdf", "cislo 4.v2", 1},
		{"Číslo 4.v2.PDF", ".pdf", "cislo 4.v2.pdf.pdf", 0},
		{"Code", "", "cade", 0},
	} {
		t.Run(tt.search, func(t *testing.T) {
			r := filepicker.New(registry.AttachmentQuery{Search: tt.search})
			r.Add(&models.FileEntity{File: &models.File{Path: tt.filename, Ext: tt.ext}}, false, nil)
			_, total := r.Page(0, 20)
			qt.New(t).Assert(total, qt.Equals, tt.want)
		})
	}
}
