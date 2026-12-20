package apiserver_test

import (
	"encoding/json"
	"net/http"
	"net/url"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
)

func TestIntakeAssetDelivery_BodyFormats(t *testing.T) {
	tests := []struct {
		name string
		body func(*qt.C, url.Values) (string, []byte)
	}{
		{name: "json", body: func(_ *qt.C, fields url.Values) (string, []byte) {
			flat := make(map[string]string, len(fields))
			for key := range fields {
				flat[key] = fields.Get(key)
			}
			return "application/json", must.Must(json.Marshal(flat))
		}},
		{name: "form", body: func(_ *qt.C, fields url.Values) (string, []byte) {
			return "application/x-www-form-urlencoded", []byte(fields.Encode())
		}},
		{name: "multipart", body: func(c *qt.C, fields url.Values) (string, []byte) {
			return multipartDelivery(c, fields, "file", "warranty.pdf", []byte("%PDF-1.7\n warranty"))
		}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			env, _ := newIntakeDeliveryEnv(c)
			ctx := env.groupCtx()
			regs := env.groupRegistries()
			item := must.Must(regs.CommodityRegistry.Create(ctx, models.Commodity{
				Name: "Existing drill", ShortName: "Drill", Count: 1, Type: models.CommodityTypeOther,
				Status: models.CommodityStatusInUse, Tags: models.ValuerSlice[string]{},
			}))
			fileCount := len(must.Must(regs.FileRegistry.List(ctx)))
			token := env.mint(map[string]any{"scope": "intake", "group_id": env.group.ID})
			path := env.groupPath(env.group, "/intake")
			fields := paperlessForm("117")
			fields.Set("document_type", "warranty")
			fields.Set("asset_id", "not-an-asset")
			kind, body := tt.body(c, fields)
			bad := env.raw(token.Secret, path, kind, body)
			c.Assert(bad.Code, qt.Equals, http.StatusUnprocessableEntity)
			c.Check(bad.Body.String(), qt.Contains, "asset_id")
			fields.Set("asset_id", "999999")
			kind, body = tt.body(c, fields)
			missing := env.raw(token.Secret, path, kind, body)
			c.Assert(missing.Code, qt.Equals, http.StatusUnprocessableEntity)
			c.Check(errorCode(c, missing), qt.Equals, "intake.asset_not_found")
			c.Check(must.Must(regs.IntakeDocumentRegistry.List(ctx)), qt.HasLen, 0)
			c.Check(must.Must(regs.FileRegistry.List(ctx)), qt.HasLen, fileCount)

			fields.Set("asset_id", models.FormatAssetID(*item.AssetNumber))
			kind, body = tt.body(c, fields)
			ok := env.raw(token.Secret, path, kind, body)
			c.Assert(ok.Code, qt.Equals, http.StatusCreated, qt.Commentf("%s", ok.Body))
			result := decodeIntakeDocument(c, ok).Attributes
			c.Check(result.State, qt.Equals, models.IntakeDocumentItem)
			c.Check(result.Delivery, qt.Equals, models.IntakeDeliveryCreated)
			c.Check(*result.CommodityID, qt.Equals, item.ID)
			c.Check(result.DraftID, qt.IsNil)
			c.Check(env.openDrafts(), qt.HasLen, 0)

			fields.Set("document_id", "118")
			fields.Del("source_url")
			empty := env.raw(token.Secret, path, "application/x-www-form-urlencoded", []byte(fields.Encode()))
			c.Assert(empty.Code, qt.Equals, http.StatusUnprocessableEntity)
			c.Check(errorCode(c, empty), qt.Equals, "intake.nothing_to_attach")
		})
	}
}
