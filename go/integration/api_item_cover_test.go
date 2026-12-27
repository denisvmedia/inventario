package integration_test

import (
	"encoding/json"
	"net/http"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/internal/checkers"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// The cover of an item is a foreign key to files, which the memory registry
// does not have: only PostgreSQL refuses an empty or unknown ID, and accepts
// the ID of a file the caller cannot see.

const coverErrorPath = "$.errors[0].error.error.data.attributes.cover_file_id"

// coverAPIEnv is the API over PostgreSQL with one item in the owner's group
// and one in another user's group, each with a photo.
type coverAPIEnv struct {
	url    string
	token  string
	fs     *registry.FactorySet
	owner  apiIsolationFixture
	items  registry.CommodityRegistry
	drafts registry.CommodityDraftRegistry
	// item is the owner's item and itemPhoto its photo.
	item      *models.Commodity
	itemPhoto string
	// foreignPhoto is the photo of an item in the other user's group.
	foreignPhoto string
}

func newCoverAPIEnv(t *testing.T) *coverAPIEnv {
	t.Helper()
	c := qt.New(t)
	server, fs, owner, stranger, jwtSecret, cleanup := setupTestAPIServer(t)
	t.Cleanup(cleanup)

	env := &coverAPIEnv{
		url:    server.URL + "/api/v1/g/" + owner.group.Slug,
		token:  must.Must(generateJWTToken(owner.user, jwtSecret)),
		fs:     fs,
		owner:  owner,
		items:  must.Must(fs.CommodityRegistryFactory.CreateUserRegistry(owner.ctx)),
		drafts: must.Must(fs.CommodityDraftRegistryFactory.CreateUserRegistry(owner.ctx)),
	}
	env.item = createCoverItem(c, fs, owner, "Lamp")
	env.itemPhoto = createCoverPhoto(c, fs, owner, models.FileLinkCommodity, env.item.ID)
	foreign := createCoverItem(c, fs, stranger, "Chair")
	env.foreignPhoto = createCoverPhoto(c, fs, stranger, models.FileLinkCommodity, foreign.ID)
	return env
}

func createCoverItem(c *qt.C, fs *registry.FactorySet, f apiIsolationFixture, name string) *models.Commodity {
	c.Helper()
	items := must.Must(fs.CommodityRegistryFactory.CreateUserRegistry(f.ctx))
	item, err := items.Create(f.ctx, models.Commodity{
		Name:                  name,
		ShortName:             name,
		Type:                  models.CommodityTypeEquipment,
		Status:                models.CommodityStatusInUse,
		Count:                 1,
		OriginalPriceCurrency: "USD",
	})
	c.Assert(err, qt.IsNil)
	return item
}

func createCoverPhoto(c *qt.C, fs *registry.FactorySet, f apiIsolationFixture, entityType, entityID string) string {
	c.Helper()
	files := must.Must(fs.FileRegistryFactory.CreateUserRegistry(f.ctx))
	file, err := files.Create(f.ctx, models.FileEntity{
		Title:    "photo",
		Type:     models.FileTypeImage,
		Category: models.FileCategoryImages,
		Links:    []models.FileLink{{EntityType: entityType, EntityID: entityID, Meta: models.FileLinkMetaImages}},
		File:     &models.File{Path: "photo", OriginalPath: "photo.jpg", Ext: ".jpg", MIMEType: "image/jpeg"},
	})
	c.Assert(err, qt.IsNil)
	return file.ID
}

func (env *coverAPIEnv) attributes(name, coverID string) string {
	return `"attributes":{"name":"` + name + `","short_name":"` + name + `","type":"equipment","status":"in_use",` +
		`"count":1,"original_price_currency":"USD","cover_file_id":"` + coverID + `"}`
}

func (env *coverAPIEnv) create(c *qt.C, coverID string) (int, []byte) {
	c.Helper()
	return doTextRequest(c, http.MethodPost, env.url+"/commodities",
		`{"data":{"type":"commodities",`+env.attributes("Drill", coverID)+`}}`, env.token)
}

func (env *coverAPIEnv) update(c *qt.C, coverID string) (int, []byte) {
	c.Helper()
	return doTextRequest(c, http.MethodPut, env.url+"/commodities/"+env.item.ID,
		`{"data":{"id":"`+env.item.ID+`","type":"commodities",`+env.attributes("Lamp", coverID)+`}}`, env.token)
}

func (env *coverAPIEnv) promote(c *qt.C, draftID, coverID string) (int, []byte) {
	c.Helper()
	return doTextRequest(c, http.MethodPost, env.url+"/drafts/"+draftID+"/promote",
		`{"data":{"type":"commodities",`+env.attributes("Drill", coverID)+`},"meta":{"revision":1,"promotion_key":"promotion"}}`, env.token)
}

func (env *coverAPIEnv) draft(c *qt.C, key string) string {
	c.Helper()
	draft, _, err := env.drafts.CreateOrGet(env.owner.ctx, models.CommodityDraft{
		ClientKey: key,
		Values:    models.CommodityDraftValues{"name": "Drill"},
	})
	c.Assert(err, qt.IsNil)
	return draft.ID
}

func (env *coverAPIEnv) storedCover(c *qt.C, body []byte) *string {
	c.Helper()
	var resp struct {
		Data struct {
			ID string `json:"id"`
		} `json:"data"`
	}
	c.Assert(json.Unmarshal(body, &resp), qt.IsNil)
	item, err := env.items.Get(env.owner.ctx, resp.Data.ID)
	c.Assert(err, qt.IsNil)
	return item.CoverFileID
}

func TestAPIItemCover_EmptyMeansNoCover(t *testing.T) {
	c := qt.New(t)
	env := newCoverAPIEnv(t)

	for _, tc := range []struct {
		name   string
		status int
		send   func(c *qt.C) (int, []byte)
	}{
		{name: "create", status: http.StatusCreated, send: func(c *qt.C) (int, []byte) { return env.create(c, "") }},
		{name: "promote", status: http.StatusCreated, send: func(c *qt.C) (int, []byte) { return env.promote(c, env.draft(c, "empty"), "") }},
		{name: "update", status: http.StatusOK, send: func(c *qt.C) (int, []byte) { return env.update(c, "") }},
	} {
		c.Run(tc.name, func(c *qt.C) {
			status, body := tc.send(c)
			c.Assert(status, qt.Equals, tc.status, qt.Commentf("body=%s", body))
			c.Assert(env.storedCover(c, body), qt.IsNil)
		})
	}
}

func TestAPIItemCover_RefusesWhatIsNoPhotoOfTheItem(t *testing.T) {
	c := qt.New(t)
	env := newCoverAPIEnv(t)
	draftID := env.draft(c, "refused")
	// env.itemPhoto is a photo of the item the update changes, so the update
	// gets the photo of a second item.
	second := createCoverItem(c, env.fs, env.owner, "Desk")
	secondPhoto := createCoverPhoto(c, env.fs, env.owner, models.FileLinkCommodity, second.ID)
	itemsBefore := must.Must(env.items.Count(env.owner.ctx))

	const notAttached = "file is not attached to this commodity"
	const unknown = "no file with this ID in the group"
	for _, tc := range []struct {
		name    string
		message string
		send    func(c *qt.C) (int, []byte)
	}{
		{name: "create with an unknown file", message: unknown, send: func(c *qt.C) (int, []byte) { return env.create(c, "no-such-file") }},
		{name: "create with a photo of another item", message: notAttached, send: func(c *qt.C) (int, []byte) { return env.create(c, env.itemPhoto) }},
		{name: "create with a photo of another group", message: unknown, send: func(c *qt.C) (int, []byte) { return env.create(c, env.foreignPhoto) }},
		{name: "promote with an unknown file", message: unknown, send: func(c *qt.C) (int, []byte) { return env.promote(c, draftID, "no-such-file") }},
		{name: "promote with a photo of another item", message: "file is not attached to this draft", send: func(c *qt.C) (int, []byte) { return env.promote(c, draftID, env.itemPhoto) }},
		{name: "promote with a photo of another group", message: unknown, send: func(c *qt.C) (int, []byte) { return env.promote(c, draftID, env.foreignPhoto) }},
		{name: "update with an unknown file", message: unknown, send: func(c *qt.C) (int, []byte) { return env.update(c, "no-such-file") }},
		{name: "update with a photo of another item", message: notAttached, send: func(c *qt.C) (int, []byte) { return env.update(c, secondPhoto) }},
		{name: "update with a photo of another group", message: unknown, send: func(c *qt.C) (int, []byte) { return env.update(c, env.foreignPhoto) }},
	} {
		c.Run(tc.name, func(c *qt.C) {
			status, body := tc.send(c)
			c.Assert(status, qt.Equals, http.StatusUnprocessableEntity, qt.Commentf("body=%s", body))
			c.Assert(body, checkers.JSONPathEquals(coverErrorPath), tc.message)
		})
	}

	c.Check(must.Must(env.items.Count(env.owner.ctx)), qt.Equals, itemsBefore)
	c.Check(must.Must(env.drafts.Get(env.owner.ctx, draftID)).IsOpen(), qt.IsTrue)
	c.Check(must.Must(env.items.Get(env.owner.ctx, env.item.ID)).CoverFileID, qt.IsNil)
}

func TestAPIItemCover_PhotoOfTheDraft(t *testing.T) {
	c := qt.New(t)
	env := newCoverAPIEnv(t)
	draftID := env.draft(c, "photo")
	photo := createCoverPhoto(c, env.fs, env.owner, models.FileLinkDraft, draftID)

	status, body := env.promote(c, draftID, photo)
	c.Assert(status, qt.Equals, http.StatusCreated, qt.Commentf("body=%s", body))
	cover := env.storedCover(c, body)
	c.Assert(cover, qt.IsNotNil)
	c.Check(*cover, qt.Equals, photo)

	// The photo is the item's now and not the draft's; the retry of the
	// promotion still answers with the item.
	status, body = env.promote(c, draftID, photo)
	c.Assert(status, qt.Equals, http.StatusOK, qt.Commentf("body=%s", body))
}
