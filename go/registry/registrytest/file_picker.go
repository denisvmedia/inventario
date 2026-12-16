package registrytest

import (
	"fmt"
	"slices"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// RunFilePickerContract checks the ordering and search shared by the two stores.
func RunFilePickerContract(t *testing.T, newEnv func(*testing.T) TrashEnv) {
	t.Run("rank before paging", func(t *testing.T) {
		checkPickerPaging(t, newEnv(t))
	})
	t.Run("a draft is not an ordinary link and an export is not attachable", func(t *testing.T) {
		checkPickerLinks(t, newEnv(t))
	})
	t.Run("metadata and visible links", func(t *testing.T) {
		checkPickerMetadata(t, newEnv(t))
	})
}

func checkPickerPaging(t *testing.T, env TrashEnv) {
	t.Helper()
	c := qt.New(t)
	item := trashContractItem(c, env, "Drill")
	start := time.Date(2026, 3, 10, 0, 0, 0, 0, time.UTC)
	var linked, loose []string
	for i := range 63 {
		// The first 21 arrivals share a timestamp. Every linked
		// file is newer, so sorting only one page cannot pass.
		var items []string
		at := start
		if i >= 21 {
			at = start.Add(time.Minute)
			items = []string{item.ID}
		}
		f := coverContractFile(c, env, fmt.Sprintf("receipt %02d", i), models.FileTypeImage, models.FileCategoryImages, models.FileLinkMetaImages, at, items...)
		if len(items) == 0 {
			loose = append(loose, f.ID)
		} else {
			linked = append(linked, f.ID)
		}
	}
	slices.Sort(linked)
	slices.Reverse(linked)
	slices.Sort(loose)
	slices.Reverse(loose)
	want := slices.Concat(loose, linked)
	for _, search := range []string{"", "RECEIPT"} {
		var ids []string
		for offset := 0; offset <= 80; offset += 20 {
			files, total, err := env.Files.ListForAttachment(env.Ctx, registry.AttachmentQuery{Search: search}, offset, 20)
			c.Assert(err, qt.IsNil)
			c.Assert(total, qt.Equals, len(want))
			c.Assert(files, qt.HasLen, max(0, min(20, total-offset)))
			for _, file := range files {
				ids = append(ids, file.ID)
				if len(ids) > 21 {
					c.Assert(file.LinkTo(models.FileLinkCommodity, item.ID), qt.IsNotNil)
				}
			}
		}
		c.Assert(ids, qt.DeepEquals, want)
	}
	// With one-character differences, many receipts also qualify as
	// typo matches. Even the last linked receipt must win outright.
	last, err := env.Files.Get(env.Ctx, want[len(want)-1])
	c.Assert(err, qt.IsNil)
	page, total, err := env.Files.ListForAttachment(env.Ctx, registry.AttachmentQuery{Search: last.Title + ".jpg"}, 0, 1)
	c.Assert(err, qt.IsNil)
	c.Assert(total > 1, qt.IsTrue)
	c.Assert(page, qt.HasLen, 1)
	c.Assert(page[0].ID, qt.Equals, last.ID)
}

func checkPickerLinks(t *testing.T, env TrashEnv) {
	t.Helper()
	c := qt.New(t)
	var draftID string
	for i, link := range []models.FileLink{
		{EntityType: models.FileLinkDraft, EntityID: "draft", Meta: models.FileLinkMetaDocuments},
		{EntityType: models.FileLinkArea, EntityID: env.AreaID, Meta: models.FileLinkMetaFiles},
		{EntityType: models.FileLinkExport, EntityID: "export", Meta: "inb-2.0"},
	} {
		f, err := env.Files.Create(env.Ctx, models.FileEntity{
			Title: "Scan", Type: models.FileTypeDocument, Category: models.FileCategoryDocuments,
			File:  &models.File{Path: "Scan", Ext: ".pdf", MIMEType: "application/pdf", OriginalPath: fmt.Sprintf("key-%d", i)},
			Links: []models.FileLink{link}, CreatedAt: time.Unix(int64(i+1), 0),
		})
		c.Assert(err, qt.IsNil)
		if i == 0 {
			draftID = f.ID
		}
	}
	for _, search := range []string{"", "Scan"} {
		files, total, err := env.Files.ListForAttachment(env.Ctx, registry.AttachmentQuery{Search: search}, 0, 20)
		c.Assert(err, qt.IsNil)
		c.Assert(total, qt.Equals, 2)
		c.Assert(files, qt.HasLen, 2)
		c.Assert(files[0].ID, qt.Equals, draftID)
	}
}

func checkPickerMetadata(t *testing.T, env TrashEnv) {
	t.Helper()
	c := qt.New(t)
	item := trashContractItem(c, env, "Coffee grinder")
	at := time.Date(2026, 3, 10, 0, 0, 0, 0, time.UTC)
	f, err := env.Files.Create(env.Ctx, models.FileEntity{
		Title: "Warranty", Type: models.FileTypeDocument, Category: models.FileCategoryDocuments,
		Description: "Store purchase", Tags: models.StringSlice{"expenses"},
		File:      &models.File{Path: "Kuchyň.Ček 2026", Ext: ".pdf", MIMEType: "application/pdf", OriginalPath: "hidden-key"},
		Links:     []models.FileLink{{EntityType: models.FileLinkCommodity, EntityID: item.ID, Meta: models.FileLinkMetaDocuments}},
		CreatedAt: at,
	})
	c.Assert(err, qt.IsNil)
	for _, text := range []string{"KUCHYN.CEK 2026.pdf", "Kuchyň.Ček 2026", "ček 20", "WARRANTY", "warrnaty", "purchase", "expenses", "documents", "document", "coffee grinder"} {
		files, total, err := env.Files.ListForAttachment(env.Ctx, registry.AttachmentQuery{Search: text}, 0, 20)
		c.Assert(err, qt.IsNil)
		c.Assert(total, qt.Equals, 1, qt.Commentf("search %q", text))
		c.Assert(files, qt.HasLen, 1)
		c.Assert(files[0].ID, qt.Equals, f.ID)
	}
	for _, text := range []string{"prilis zluty", "STRASSE"} {
		query := registry.AttachmentQuery{Search: text, TagLabels: map[string]string{"expenses": "Příliš žlutý Straße"}}
		files, total, err := env.Files.ListForAttachment(env.Ctx, query, 0, 20)
		c.Assert(err, qt.IsNil)
		c.Assert(total, qt.Equals, 1, qt.Commentf("tag label %q", text))
		c.Assert(files, qt.HasLen, 1)
		c.Assert(files[0].ID, qt.Equals, f.ID)
	}
	for _, text := range []string{"hidden-key", "unknown", "%%", "___"} {
		_, total, err := env.Files.ListForAttachment(env.Ctx, registry.AttachmentQuery{Search: text}, 0, 20)
		c.Assert(err, qt.IsNil)
		c.Assert(total, qt.Equals, 0)
	}
	_, err = env.Commodities.Trash(env.Ctx, item.ID, "test", at.Add(time.Hour))
	c.Assert(err, qt.IsNil)
	_, total, err := env.Files.ListForAttachment(env.Ctx, registry.AttachmentQuery{Search: "coffee grinder"}, 0, 20)
	c.Assert(err, qt.IsNil)
	c.Assert(total, qt.Equals, 0)
	c.Assert(env.Files.Trash(env.Ctx, f.ID, "test", "", at.Add(2*time.Hour)), qt.IsNil)
	for _, text := range []string{"", "Warranty"} {
		_, total, err := env.Files.ListForAttachment(env.Ctx, registry.AttachmentQuery{Search: text}, 0, 20)
		c.Assert(err, qt.IsNil)
		c.Assert(total, qt.Equals, 0)
	}
}
