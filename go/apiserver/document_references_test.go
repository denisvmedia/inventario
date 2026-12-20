package apiserver_test

import (
	"encoding/json"
	"net/http"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
)

func TestDocumentReferenceRoutes(t *testing.T) {
	c := qt.New(t)
	env := newAPITokenEnv(c)
	member := env.addGroup(models.GroupRoleUser)
	ctx := createTestUserContextWithGroup(env.user.ID, env.user.TenantID, member.ID)
	items := must.Must(env.params.FactorySet.CommodityRegistryFactory.CreateUserRegistry(ctx))
	item := must.Must(items.Create(ctx, models.Commodity{
		Name: "Drill", ShortName: "Drill", Type: models.CommodityTypeOther, Count: 1,
		Status: models.CommodityStatusInUse, Tags: models.ValuerSlice[string]{},
	}))
	path := env.groupPath(member, "/commodities/"+item.ID+"/document-references")
	paths := env.groupPath(member, "/document-references")
	listPath := paths + "?commodity_id=" + item.ID
	previewPath := paths + "/preview"
	body := func(attrs map[string]string) map[string]any {
		return map[string]any{"data": map[string]any{"type": "document_references", "attributes": attrs}}
	}
	good := body(map[string]string{"url": "https://docs.example/documents/32/details", "title": "Original invoice"})
	bad := body(map[string]string{"url": "file:///invoice.pdf"})
	c.Check(env.session(http.MethodPost, previewPath, bad).Code, qt.Equals, http.StatusUnprocessableEntity)
	preview := env.session(http.MethodPost, previewPath, good)
	c.Assert(preview.Code, qt.Equals, http.StatusOK)
	c.Check(preview.Header().Get("Cache-Control"), qt.Equals, "no-store")
	var info jsonapi.DocumentReferencePreviewResponse
	c.Assert(json.Unmarshal(preview.Body.Bytes(), &info), qt.IsNil)
	c.Check(info.Meta.Title, qt.Equals, "Paperless-ngx document 32")
	c.Check(info.Meta.LinkedItems, qt.Equals, 0)
	c.Check(env.session(http.MethodGet, paths, nil).Code, qt.Equals, http.StatusUnprocessableEntity)
	c.Check(env.session(http.MethodPost, path, bad).Code, qt.Equals, http.StatusUnprocessableEntity)
	first := env.session(http.MethodPost, path, good)
	c.Assert(first.Code, qt.Equals, http.StatusCreated, qt.Commentf("%s", first.Body))
	var single jsonapi.DocumentReferenceResponse
	c.Assert(json.Unmarshal(first.Body.Bytes(), &single), qt.IsNil)
	c.Check(single.Data.Attributes.URL, qt.Equals, "https://docs.example/documents/32/")
	c.Check(single.Data.Attributes.CommodityIDs, qt.DeepEquals, []string{item.ID})
	id := single.Data.ID
	c.Assert(id, qt.Not(qt.Equals), "")
	preview = env.session(http.MethodPost, previewPath, body(map[string]string{"url": "https://docs.example/documents/32/notes"}))
	c.Assert(preview.Code, qt.Equals, http.StatusOK)
	c.Assert(json.Unmarshal(preview.Body.Bytes(), &info), qt.IsNil)
	c.Check(info.Meta.Title, qt.Equals, "Original invoice")
	c.Check(info.Meta.LinkedItems, qt.Equals, 1)
	c.Check(env.session(http.MethodPost, path, good).Code, qt.Equals, http.StatusOK)
	rename := body(map[string]string{"title": "Renamed invoice"})
	c.Check(env.session(http.MethodPatch, paths+"/"+id, body(nil)).Code, qt.Equals, http.StatusUnprocessableEntity)
	c.Check(env.session(http.MethodPatch, paths+"/"+id, rename).Code, qt.Equals, http.StatusOK)
	readOnly := env.mint(map[string]any{"scope": "read_only", "group_id": member.ID})
	list := env.withToken(readOnly.Secret, http.MethodGet, listPath, nil)
	c.Assert(list.Code, qt.Equals, http.StatusOK)
	var refs jsonapi.DocumentReferencesResponse
	c.Assert(json.Unmarshal(list.Body.Bytes(), &refs), qt.IsNil)
	c.Assert(refs.Data, qt.HasLen, 1)
	c.Check(refs.Data[0].Attributes.Title, qt.Equals, "Renamed invoice")
	c.Assert(refs.Meta, qt.IsNotNil)
	c.Check(refs.Meta.LinkedItems[item.ID], qt.Equals, jsonapi.LinkedItemSummary{Name: "Drill"})
	c.Check(env.withToken(readOnly.Secret, http.MethodPost, path, good).Code, qt.Equals, http.StatusForbidden)
	c.Check(env.withToken(readOnly.Secret, http.MethodPatch, paths+"/"+id, rename).Code, qt.Equals, http.StatusForbidden)

	intake := env.mint(map[string]any{"scope": "intake", "group_id": member.ID})
	for _, route := range []struct {
		method, path string
		body         any
	}{
		{http.MethodGet, listPath, nil},
		{http.MethodPost, path, good},
		{http.MethodPost, previewPath, good},
		{http.MethodPatch, paths + "/" + id, rename},
		{http.MethodDelete, path + "/" + id, nil},
	} {
		res := env.withToken(intake.Secret, route.method, route.path, route.body)
		c.Assert(res.Code, qt.Equals, http.StatusForbidden)
		c.Check(errorCode(c, res), qt.Equals, "api_token.scope_not_allowed")
	}

	env.setRole(member, models.GroupRoleViewer)
	c.Check(env.session(http.MethodGet, listPath, nil).Code, qt.Equals, http.StatusOK)
	c.Check(env.session(http.MethodPost, path, good).Code, qt.Equals, http.StatusForbidden)
	c.Check(env.session(http.MethodPost, previewPath, good).Code, qt.Equals, http.StatusForbidden)
	c.Check(env.session(http.MethodPatch, paths+"/"+id, rename).Code, qt.Equals, http.StatusForbidden)
	c.Check(env.session(http.MethodDelete, path+"/"+id, nil).Code, qt.Equals, http.StatusForbidden)
	env.setRole(member, models.GroupRoleUser)
	c.Check(env.session(http.MethodDelete, path+"/"+id, nil).Code, qt.Equals, http.StatusNoContent)
	c.Check(env.session(http.MethodDelete, path+"/"+id, nil).Code, qt.Equals, http.StatusNotFound)
	c.Check(env.session(http.MethodPatch, paths+"/"+id, rename).Code, qt.Equals, http.StatusNotFound)
}
