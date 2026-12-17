package apiserver_test

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/internal/checkers"
	"go.5x5.cz/inventario/models"
)

// GET /commodities/counts counts the types over every live item, drafts and
// inactive items included, and the warranty statuses over the items the list
// shows with include_inactive=false, each bucket matching the list's
// warranty_status filter. Items in Trash count in neither.
func TestCommodityCounts(t *testing.T) {
	c := qt.New(t)

	params, testUser, testGroup := newParams()
	ctx := createTestUserContextWithGroup(testUser.ID, testUser.TenantID, testGroup.ID)
	commodityReg := must.Must(params.FactorySet.CommodityRegistryFactory.CreateUserRegistry(ctx))

	// newParams seeds a furniture and an electronics item in use, neither
	// with a warranty.
	inTenDays := time.Now().UTC().AddDate(0, 0, 10).Format("2006-01-02")
	for _, seed := range []struct {
		name     string
		typ      models.CommodityType
		status   models.CommodityStatus
		draft    bool
		trashed  bool
		warranty string
	}{
		{name: "Kettle", typ: models.CommodityTypeWhiteGoods, warranty: inTenDays},
		{name: "Toaster", typ: models.CommodityTypeWhiteGoods, warranty: "2000-01-01"},
		{name: "Fridge", typ: models.CommodityTypeWhiteGoods, warranty: "2099-01-01"},
		{name: "Laptop", typ: models.CommodityTypeElectronics, draft: true, warranty: "2099-01-01"},
		{name: "Bike", typ: models.CommodityTypeEquipment, status: models.CommodityStatusSold, warranty: "2099-01-01"},
		{name: "Lamp", typ: models.CommodityTypeOther, trashed: true, warranty: "2099-01-01"},
	} {
		status := seed.status
		if status == "" {
			status = models.CommodityStatusInUse
		}
		created := must.Must(commodityReg.Create(ctx, models.Commodity{
			Name:                  seed.name,
			ShortName:             seed.name,
			Type:                  seed.typ,
			OriginalPriceCurrency: models.Currency("USD"),
			Count:                 1,
			Status:                status,
			Draft:                 seed.draft,
			WarrantyExpiresAt:     models.ToPDate(models.Date(seed.warranty)),
		}))
		if seed.trashed {
			must.Must(commodityReg.Trash(ctx, created.ID, "test", time.Now()))
		}
	}

	handler := apiserver.APIServer(params, &mockRestoreWorker{})
	get := func(c *qt.C, path string) []byte {
		c.Helper()
		req := must.Must(http.NewRequest("GET", "/api/v1/g/"+testGroup.Slug+path, nil))
		addTestUserAuthHeader(req, testUser.ID)
		rr := httptest.NewRecorder()
		handler.ServeHTTP(rr, req)
		c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf("GET %s: %s", path, rr.Body.String()))
		return rr.Body.Bytes()
	}

	warranties := map[string]any{
		"active":   float64(1),
		"expiring": float64(1),
		"expired":  float64(1),
		"none":     float64(2),
	}
	body := get(c, "/commodities/counts")
	c.Check(body, checkers.JSONPathEquals("$.data.types"), map[string]any{
		"furniture":   float64(1),
		"electronics": float64(2),
		"white_goods": float64(3),
		"equipment":   float64(1),
	})
	c.Check(body, checkers.JSONPathEquals("$.data.warranty_statuses"), warranties)

	for status, want := range warranties {
		c.Run("the "+status+" count is the list's total for it", func(c *qt.C) {
			list := get(c, "/commodities?include_inactive=false&warranty_status="+status)
			c.Check(list, checkers.JSONPathEquals("$.meta.commodities"), want)
		})
	}
}
