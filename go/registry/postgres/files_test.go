package postgres_test

import (
	"context"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
)

// fileScope is a registry set with the context its user works in.
type fileScope struct {
	ctx context.Context
	set *registry.Set
}

// fileListFixture holds files as Get (or GetTrashed) reads them back, by
// title. The test group A holds live, trashed and zero-size files; a second
// group B of the same tenant and a second tenant hold one or two files each.
//
//	title            scope     type      size  created  links                                   trashed
//	photo-front      A         image     2048  01-01    commodity item-1 images
//	photo-back       A         image     0     01-02    commodity item-1 images, location loc-9 images
//	receipt          A         document  512   01-03    commodity item-1 invoices
//	photo-side       A         image     0     01-04    commodity item-2 images, location item-1 images
//	photo-trashed    A         image     4096  01-05    commodity item-1 images                 on its own, 02-01
//	manual-trashed   A         document  0     01-06                                            on its own, 02-03
//	photo-with-item  A         image     100   01-07                                            with item-1, 02-05
//	group-b-photo    B         image     0     01-08    commodity item-1 images
//	group-b-trashed  B         image     300   01-10                                            on its own, 02-07
//	tenant-b-photo   tenant B  image     0     01-09
type fileListFixture struct {
	a, b, tenantB fileScope
	tenantA       string
	tenantBID     string
	service       registry.FileRegistry
	stored        map[string]*models.FileEntity
}

func newFileListFixture(t *testing.T) fileListFixture {
	t.Helper()
	c := qt.New(t)

	setA, cleanup := setupTestRegistrySet(t)
	t.Cleanup(cleanup)
	user := getTestUser(c, setA)
	setB, _ := newSecondGroupSet(t, user)

	pool, err := getOrCreatePool(skipIfNoPostgreSQL(t))
	c.Assert(err, qt.IsNil)
	fs := createRegistrySetFromPool(pool)
	bg := context.Background()
	tenantB := mustCreateTenant(c, bg, fs, "tenant-b-file-lists")
	userB := mustCreateUser(c, bg, fs, tenantB, "user-b@file-lists.example")
	groupTB := mustCreateActiveGroup(c, bg, fs, tenantB, userB.ID)
	dbx := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")

	fx := fileListFixture{
		a:         fileScope{ctx: appctx.WithUser(bg, user), set: setA},
		b:         fileScope{ctx: appctx.WithUser(bg, user), set: setB},
		tenantB:   fileScope{ctx: appctx.WithUser(bg, userB), set: postgres.NewRegistrySetWithUserAndGroupID(dbx, userB.ID, tenantB, groupTB)},
		tenantA:   user.TenantID,
		tenantBID: tenantB,
		service:   fs.FileRegistryFactory.CreateServiceRegistry(),
		stored:    make(map[string]*models.FileEntity),
	}

	link := func(entityType, entityID, meta string) models.FileLink {
		return models.FileLink{EntityType: entityType, EntityID: entityID, Meta: meta}
	}
	specs := []struct {
		scope    fileScope
		title    string
		typ      models.FileType
		category models.FileCategory
		size     int64
		day      int
		links    []models.FileLink
	}{
		{scope: fx.a, title: "photo-front", typ: models.FileTypeImage, category: models.FileCategoryImages, size: 2048, day: 1,
			links: []models.FileLink{link("commodity", "item-1", "images")}},
		{scope: fx.a, title: "photo-back", typ: models.FileTypeImage, category: models.FileCategoryImages, size: 0, day: 2,
			links: []models.FileLink{link("commodity", "item-1", "images"), link("location", "loc-9", "images")}},
		{scope: fx.a, title: "receipt", typ: models.FileTypeDocument, category: models.FileCategoryDocuments, size: 512, day: 3,
			links: []models.FileLink{link("commodity", "item-1", "invoices")}},
		{scope: fx.a, title: "photo-side", typ: models.FileTypeImage, category: models.FileCategoryImages, size: 0, day: 4,
			links: []models.FileLink{link("commodity", "item-2", "images"), link("location", "item-1", "images")}},
		{scope: fx.a, title: "photo-trashed", typ: models.FileTypeImage, category: models.FileCategoryImages, size: 4096, day: 5,
			links: []models.FileLink{link("commodity", "item-1", "images")}},
		{scope: fx.a, title: "manual-trashed", typ: models.FileTypeDocument, category: models.FileCategoryDocuments, size: 0, day: 6},
		{scope: fx.a, title: "photo-with-item", typ: models.FileTypeImage, category: models.FileCategoryImages, size: 100, day: 7},
		{scope: fx.b, title: "group-b-photo", typ: models.FileTypeImage, category: models.FileCategoryImages, size: 0, day: 8,
			links: []models.FileLink{link("commodity", "item-1", "images")}},
		{scope: fx.b, title: "group-b-trashed", typ: models.FileTypeImage, category: models.FileCategoryImages, size: 300, day: 10},
		{scope: fx.tenantB, title: "tenant-b-photo", typ: models.FileTypeImage, category: models.FileCategoryImages, size: 0, day: 9},
	}
	for i, spec := range specs {
		seed := models.FileEntity{
			Title:       spec.title,
			Description: "description of " + spec.title,
			Type:        spec.typ,
			Category:    spec.category,
			Tags:        models.StringSlice{"tag-" + spec.title, "shared-tag"},
			CreatedAt:   time.Date(2026, 1, spec.day, 10, 0, 0, 123456789, time.UTC),
			Links:       spec.links,
			File: &models.File{
				Path:               "blobs/" + spec.title,
				OriginalPath:       spec.title + ".original",
				Ext:                ".ext" + spec.title,
				MIMEType:           "application/x-" + spec.title,
				SizeBytes:          spec.size,
				SHA256:             strings.Repeat(strconv.FormatInt(int64(i+1), 16), 64),
				ThumbnailsOriented: i%2 == 0,
			},
		}
		created, err := spec.scope.set.FileRegistry.Create(spec.scope.ctx, seed)
		c.Assert(err, qt.IsNil)
		got, err := spec.scope.set.FileRegistry.Get(spec.scope.ctx, created.ID)
		c.Assert(err, qt.IsNil)

		c.Assert(got.Title, qt.Equals, seed.Title)
		c.Assert(got.Description, qt.Equals, seed.Description)
		c.Assert(got.Type, qt.Equals, seed.Type)
		c.Assert(got.Category, qt.Equals, seed.Category)
		c.Assert(got.Tags, qt.DeepEquals, seed.Tags)
		c.Assert(got.CreatedAt, qt.DeepEquals, models.DBTime(seed.CreatedAt))
		c.Assert(got.Path, qt.Equals, seed.Path)
		c.Assert(got.OriginalPath, qt.Equals, seed.OriginalPath)
		c.Assert(got.Ext, qt.Equals, seed.Ext)
		c.Assert(got.MIMEType, qt.Equals, seed.MIMEType)
		c.Assert(got.SizeBytes, qt.Equals, seed.SizeBytes)
		c.Assert(got.SHA256, qt.Equals, seed.SHA256)
		c.Assert(got.ThumbnailsOriented, qt.Equals, seed.ThumbnailsOriented)
		c.Assert(got.Links, qt.HasLen, len(seed.Links))
		for j, l := range seed.Links {
			c.Assert([]string{got.Links[j].EntityType, got.Links[j].EntityID, got.Links[j].Meta}, qt.DeepEquals, []string{l.EntityType, l.EntityID, l.Meta})
		}
		fx.stored[spec.title] = got
	}

	trashes := []struct {
		scope         fileScope
		title         string
		withCommodity *string
		at            time.Time
	}{
		{scope: fx.a, title: "photo-trashed", at: time.Date(2026, 2, 1, 8, 0, 0, 111111111, time.UTC)},
		{scope: fx.a, title: "manual-trashed", at: time.Date(2026, 2, 3, 8, 0, 0, 222222222, time.UTC)},
		{scope: fx.a, title: "photo-with-item", withCommodity: new("item-1"), at: time.Date(2026, 2, 5, 8, 0, 0, 333333333, time.UTC)},
		{scope: fx.b, title: "group-b-trashed", at: time.Date(2026, 2, 7, 8, 0, 0, 444444444, time.UTC)},
	}
	for _, tr := range trashes {
		id := fx.stored[tr.title].ID
		err := tr.scope.set.FileRegistry.Trash(tr.scope.ctx, id, user.ID, valueOr(tr.withCommodity), tr.at)
		c.Assert(err, qt.IsNil)
		got, err := tr.scope.set.FileRegistry.GetTrashed(tr.scope.ctx, id)
		c.Assert(err, qt.IsNil)
		c.Assert(got.DeletedAt, qt.DeepEquals, new(models.DBTime(tr.at)))
		c.Assert(got.DeletedBy, qt.DeepEquals, new(user.ID))
		c.Assert(got.DeletedWithCommodityID, qt.DeepEquals, tr.withCommodity)
		fx.stored[tr.title] = got
	}

	return fx
}

// valueOr returns *p, or "" for a nil p.
func valueOr(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}

// pick returns the stored files with the given titles, in that order.
func (fx fileListFixture) pick(titles ...string) []*models.FileEntity {
	out := make([]*models.FileEntity, 0, len(titles))
	for _, title := range titles {
		out = append(out, fx.stored[title])
	}
	return out
}

func sortFilesByID(files []*models.FileEntity) {
	slices.SortFunc(files, func(a, b *models.FileEntity) int { return strings.Compare(a.ID, b.ID) })
}

// TestFileRegistry_ListByType lists the group's live files of one type. A file
// of another type, a trashed file and another group's file are left out, and
// every file must equal the stored row field by field, links included.
func TestFileRegistry_ListByType(t *testing.T) {
	fx := newFileListFixture(t)

	testCases := []struct {
		name     string
		fileType models.FileType
		want     []*models.FileEntity
	}{
		{name: "images", fileType: models.FileTypeImage, want: fx.pick("photo-front", "photo-back", "photo-side")},
		{name: "documents", fileType: models.FileTypeDocument, want: fx.pick("receipt")},
		{name: "a type no file has", fileType: models.FileTypeVideo, want: fx.pick()},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			got, err := fx.a.set.FileRegistry.ListByType(fx.a.ctx, tc.fileType)
			c.Assert(err, qt.IsNil)
			// ListByType has no defined order.
			sortFilesByID(got)
			sortFilesByID(tc.want)
			c.Assert(got, qt.HasLen, len(tc.want))
			for i := range tc.want {
				c.Assert(got[i], qt.DeepEquals, tc.want[i])
			}
		})
	}
}

// TestFileRegistry_ListByTenant lists every file of a tenant in service mode,
// newest first: both groups' files and trashed files come back, another
// tenant's file does not. Every file must equal the stored row field by field.
func TestFileRegistry_ListByTenant(t *testing.T) {
	fx := newFileListFixture(t)

	testCases := []struct {
		name     string
		tenantID string
		want     []*models.FileEntity
	}{
		{name: "tenant with two groups", tenantID: fx.tenantA, want: fx.pick(
			"group-b-trashed", "group-b-photo", "photo-with-item", "manual-trashed", "photo-trashed",
			"photo-side", "receipt", "photo-back", "photo-front",
		)},
		{name: "other tenant", tenantID: fx.tenantBID, want: fx.pick("tenant-b-photo")},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			got, err := fx.service.ListByTenant(context.Background(), tc.tenantID)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.DeepEquals, tc.want)
		})
	}
}

// TestFileRegistry_ListByLinkedEntityAndMeta lists the group's live files
// linked to one entity under one meta, newest first. A link under another
// meta or to another entity (a location that shares the item's id included),
// a trashed file and another group's file are left out. Every file must equal the stored row field by field, all of its links
// included.
func TestFileRegistry_ListByLinkedEntityAndMeta(t *testing.T) {
	fx := newFileListFixture(t)

	testCases := []struct {
		name       string
		entityType string
		entityID   string
		meta       string
		want       []*models.FileEntity
	}{
		{name: "item images", entityType: "commodity", entityID: "item-1", meta: "images", want: fx.pick("photo-back", "photo-front")},
		{name: "item invoices", entityType: "commodity", entityID: "item-1", meta: "invoices", want: fx.pick("receipt")},
		{name: "other item", entityType: "commodity", entityID: "item-2", meta: "images", want: fx.pick("photo-side")},
		{name: "location", entityType: "location", entityID: "loc-9", meta: "images", want: fx.pick("photo-back")},
		{name: "location under the item's id", entityType: "location", entityID: "item-1", meta: "images", want: fx.pick("photo-side")},
		{name: "meta no link has", entityType: "commodity", entityID: "item-1", meta: "manuals", want: fx.pick()},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			got, err := fx.a.set.FileRegistry.ListByLinkedEntityAndMeta(fx.a.ctx, tc.entityType, tc.entityID, tc.meta)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.HasLen, len(tc.want))
			for i := range tc.want {
				c.Assert(got[i], qt.DeepEquals, tc.want[i])
			}
		})
	}
}

// TestFileRegistry_ListPendingSizeBackfill lists the files that have no size
// yet, oldest first, across groups and tenants (the backfill runs in service
// mode) and trashed or not, up to the limit. A file with a size is left out.
// The rows carry no links; every other field must equal the stored row.
func TestFileRegistry_ListPendingSizeBackfill(t *testing.T) {
	fx := newFileListFixture(t)

	withoutLinks := func(files []*models.FileEntity) []*models.FileEntity {
		out := make([]*models.FileEntity, 0, len(files))
		for _, f := range files {
			out = append(out, new(*f))
			out[len(out)-1].Links = nil
		}
		return out
	}

	testCases := []struct {
		name  string
		limit int
		want  []*models.FileEntity
	}{
		{name: "limit below the backlog", limit: 2, want: withoutLinks(fx.pick("photo-back", "photo-side"))},
		{name: "limit above the backlog", limit: 100, want: withoutLinks(fx.pick("photo-back", "photo-side", "manual-trashed", "group-b-photo", "tenant-b-photo"))},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			got, err := fx.service.ListPendingSizeBackfill(context.Background(), tc.limit)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.DeepEquals, tc.want)
		})
	}
}

// TestFileRegistry_ListTrashed lists a page of the group's files trashed on
// their own, most recently trashed first. A file trashed with its item, a
// live file and another group's trashed file are left out. Every file must
// equal the stored row field by field, links included.
func TestFileRegistry_ListTrashed(t *testing.T) {
	fx := newFileListFixture(t)

	testCases := []struct {
		name   string
		offset int
		limit  int
		want   []*models.FileEntity
	}{
		{name: "whole list", offset: 0, limit: 10, want: fx.pick("manual-trashed", "photo-trashed")},
		{name: "second page", offset: 1, limit: 1, want: fx.pick("photo-trashed")},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			got, total, err := fx.a.set.FileRegistry.ListTrashed(fx.a.ctx, tc.offset, tc.limit)
			c.Assert(err, qt.IsNil)
			c.Assert(total, qt.Equals, 2)
			c.Assert(got, qt.DeepEquals, tc.want)
		})
	}
}
