package apiserver_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strconv"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/internal/checkers"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

const itemCoverErrorPath = "$.errors[0].error.error.data.attributes.cover_file_id"

// itemCoverEnv sends the three requests that carry cover_file_id with the
// whole item: creating it, promoting a draft and updating it.
type itemCoverEnv struct {
	*trashAPIEnv
	regs *registry.Set
	// item is the item the updates change.
	item *models.Commodity
}

func newItemCoverEnv(c *qt.C) *itemCoverEnv {
	c.Helper()
	env := &itemCoverEnv{trashAPIEnv: newTrashAPIEnv(c)}
	env.regs = getRegistrySetFromParams(env.params, env.user)
	env.item = env.newItem("Lamp")
	return env
}

func (e *itemCoverEnv) newItem(name string) *models.Commodity {
	e.c.Helper()
	item, err := e.regs.CommodityRegistry.Create(context.Background(), models.Commodity{
		Name: name, ShortName: name, Type: models.CommodityTypeEquipment, Status: models.CommodityStatusInUse,
		Count: 1, OriginalPriceCurrency: "USD",
	})
	e.c.Assert(err, qt.IsNil)
	return item
}

func (e *itemCoverEnv) newDraft(key string) string {
	e.c.Helper()
	rr := e.do(http.MethodPost, "/drafts", draftCreateBody(key, "Drill"))
	e.c.Assert(rr.Code, qt.Equals, http.StatusCreated, qt.Commentf("body=%s", rr.Body.String()))
	return decodeDraft(e.c, rr.Body.Bytes()).Data.ID
}

func (e *itemCoverEnv) newFile(entityType, entityID, meta string) string {
	e.c.Helper()
	file, err := e.regs.FileRegistry.Create(context.Background(), models.FileEntity{
		Title:    "photo",
		Type:     models.FileTypeImage,
		Category: models.FileCategoryImages,
		Links:    []models.FileLink{{EntityType: entityType, EntityID: entityID, Meta: meta}},
		File:     &models.File{Path: "photo", OriginalPath: "photo.jpg", Ext: ".jpg", MIMEType: "image/jpeg"},
	})
	e.c.Assert(err, qt.IsNil)
	return file.ID
}

func itemCoverAttributes(name, coverID string, revision int) string {
	return `"attributes":{"name":"` + name + `","short_name":"` + name + `","type":"equipment","status":"in_use","count":1,` +
		`"original_price_currency":"USD","revision":` + strconv.Itoa(revision) + `,"cover_file_id":"` + coverID + `"}`
}

func (e *itemCoverEnv) create(coverID string) *httptest.ResponseRecorder {
	e.c.Helper()
	return e.do(http.MethodPost, "/commodities", `{"data":{"type":"commodities",`+itemCoverAttributes("Drill", coverID, 0)+`}}`)
}

func (e *itemCoverEnv) promote(draftID, coverID string, revision int) *httptest.ResponseRecorder {
	e.c.Helper()
	return e.do(http.MethodPost, "/drafts/"+draftID+"/promote", `{"data":{"type":"commodities",`+itemCoverAttributes("Drill", coverID, 0)+
		`},"meta":{"revision":`+strconv.Itoa(revision)+`,"promotion_key":"promotion"}}`)
}

func (e *itemCoverEnv) update(coverID string, revision int) *httptest.ResponseRecorder {
	e.c.Helper()
	return e.do(http.MethodPut, "/commodities/"+e.item.ID,
		`{"data":{"id":"`+e.item.ID+`","type":"commodities",`+itemCoverAttributes("Lamp", coverID, revision)+`}}`)
}

func (e *itemCoverEnv) storedCover(rr *httptest.ResponseRecorder) *string {
	e.c.Helper()
	var resp jsonapi.CommodityResponse
	e.c.Assert(json.Unmarshal(rr.Body.Bytes(), &resp), qt.IsNil)
	e.c.Assert(resp.Data, qt.IsNotNil)
	return must.Must(e.regs.CommodityRegistry.Get(context.Background(), resp.Data.ID)).CoverFileID
}

func TestItemCover_EmptyMeansNoCover(t *testing.T) {
	for _, tc := range []struct {
		name   string
		status int
		send   func(env *itemCoverEnv) *httptest.ResponseRecorder
	}{
		{"create", http.StatusCreated, func(env *itemCoverEnv) *httptest.ResponseRecorder { return env.create("") }},
		{"create with a blank ID", http.StatusCreated, func(env *itemCoverEnv) *httptest.ResponseRecorder { return env.create(" ") }},
		{"promote", http.StatusCreated, func(env *itemCoverEnv) *httptest.ResponseRecorder { return env.promote(env.newDraft("empty"), "", 1) }},
		{"update", http.StatusOK, func(env *itemCoverEnv) *httptest.ResponseRecorder { return env.update("", 0) }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			env := newItemCoverEnv(c)

			rr := tc.send(env)
			c.Assert(rr.Code, qt.Equals, tc.status, qt.Commentf("body=%s", rr.Body.String()))
			c.Assert(env.storedCover(rr), qt.IsNil)
		})
	}
}

func TestItemCover_RefusesWhatIsNoPhotoOfTheItem(t *testing.T) {
	c := qt.New(t)
	env := newItemCoverEnv(c)
	ctx := context.Background()
	other := env.newItem("Desk")
	otherPhoto := env.newFile(models.FileLinkCommodity, other.ID, models.FileLinkMetaImages)
	draftID := env.newDraft("refused")
	draftDocument := env.newFile(models.FileLinkDraft, draftID, models.FileLinkMetaDocuments)
	itemsBefore := must.Must(env.regs.CommodityRegistry.Count(ctx))

	for _, tc := range []struct {
		name    string
		message string
		send    func() *httptest.ResponseRecorder
	}{
		{"create with an unknown file", "no file with this ID in the group", func() *httptest.ResponseRecorder { return env.create("no-such-file") }},
		{"create with a photo of another item", "file is not attached to this commodity", func() *httptest.ResponseRecorder { return env.create(otherPhoto) }},
		{"promote with an unknown file", "no file with this ID in the group", func() *httptest.ResponseRecorder { return env.promote(draftID, "no-such-file", 1) }},
		{"promote with a photo of another item", "file is not attached to this draft", func() *httptest.ResponseRecorder { return env.promote(draftID, otherPhoto, 1) }},
		{"promote with a document of the draft", "file is not attached to this draft as a photo", func() *httptest.ResponseRecorder { return env.promote(draftID, draftDocument, 1) }},
		{"update with an unknown file", "no file with this ID in the group", func() *httptest.ResponseRecorder { return env.update("no-such-file", 0) }},
		{"update with a photo of another item", "file is not attached to this commodity", func() *httptest.ResponseRecorder { return env.update(otherPhoto, 0) }},
	} {
		c.Run(tc.name, func(c *qt.C) {
			rr := tc.send()
			c.Assert(rr.Code, qt.Equals, http.StatusUnprocessableEntity, qt.Commentf("body=%s", rr.Body.String()))
			c.Assert(rr.Body.String(), checkers.JSONPathEquals(itemCoverErrorPath), tc.message)
		})
	}

	c.Check(must.Must(env.regs.CommodityRegistry.Count(ctx)), qt.Equals, itemsBefore)
	c.Check(must.Must(env.regs.CommodityDraftRegistry.Get(ctx, draftID)).IsOpen(), qt.IsTrue)
	c.Check(must.Must(env.regs.CommodityRegistry.Get(ctx, env.item.ID)).CoverFileID, qt.IsNil)
}

func TestItemCover_PromoteTakesAPhotoOfTheDraft(t *testing.T) {
	c := qt.New(t)
	env := newItemCoverEnv(c)
	draftID := env.newDraft("photo")
	photo := env.newFile(models.FileLinkDraft, draftID, models.FileLinkMetaImages)

	rr := env.promote(draftID, photo, 1)
	c.Assert(rr.Code, qt.Equals, http.StatusCreated, qt.Commentf("body=%s", rr.Body.String()))
	c.Assert(env.storedCover(rr), qt.DeepEquals, &photo)

	// The promotion moved the photo to the item, so it is no photo of the
	// draft any more; the retry still gets the item.
	rr = env.promote(draftID, photo, 1)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", rr.Body.String()))
}

// A promotion from an older revision gets the conflict, not a refusal of a
// cover the draft may have lost in the change the client has not seen.
func TestItemCover_PromoteFromAnOlderRevisionIsAConflict(t *testing.T) {
	c := qt.New(t)
	env := newItemCoverEnv(c)
	draftID := env.newDraft("stale")
	rr := env.do(http.MethodPut, "/drafts/"+draftID, draftSaveBody("1", "Cordless drill"))
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", rr.Body.String()))

	rr = env.promote(draftID, "no-such-file", 1)
	c.Assert(rr.Code, qt.Equals, http.StatusConflict, qt.Commentf("body=%s", rr.Body.String()))
	c.Assert(rr.Body.String(), checkers.JSONPathEquals("$.errors[0].code"), apiserver.DraftRevisionConflictCode)
}

func TestItemCover_UpdateTakesAPhotoOfTheItem(t *testing.T) {
	c := qt.New(t)
	env := newItemCoverEnv(c)
	photo := env.newFile(models.FileLinkCommodity, env.item.ID, models.FileLinkMetaImages)

	rr := env.update(photo, 0)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", rr.Body.String()))
	c.Assert(env.storedCover(rr), qt.DeepEquals, &photo)
}

// Clients send an item back as they read it. The cover of an item whose photo
// went to Trash stays in the row, and saving the item must stay possible.
func TestItemCover_UpdateKeepsACoverInTrash(t *testing.T) {
	c := qt.New(t)
	env := newItemCoverEnv(c)
	photo := env.newFile(models.FileLinkCommodity, env.item.ID, models.FileLinkMetaImages)
	rr := env.update(photo, 0)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", rr.Body.String()))
	rr = env.do(http.MethodDelete, "/files/"+photo, "")
	c.Assert(rr.Code, qt.Equals, http.StatusNoContent, qt.Commentf("body=%s", rr.Body.String()))

	rr = env.update(photo, 0)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", rr.Body.String()))
	c.Assert(env.storedCover(rr), qt.DeepEquals, &photo)
}

func TestItemCover_UpdateFromAnOlderRevisionIsAConflict(t *testing.T) {
	c := qt.New(t)
	env := newItemCoverEnv(c)
	rr := env.update("", 0)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", rr.Body.String()))

	rr = env.update("no-such-file", 1)
	c.Assert(rr.Code, qt.Equals, http.StatusConflict, qt.Commentf("body=%s", rr.Body.String()))
	c.Assert(rr.Body.String(), checkers.JSONPathEquals("$.errors[0].code"), "commodity.revision_conflict")
}
