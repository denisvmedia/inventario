package apiserver_test

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-chi/chi/v5"
	"github.com/go-extras/go-kit/must"
	"github.com/shopspring/decimal"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
)

func setupValuesTestData(c *qt.C) (*registry.FactorySet, *models.User) {
	c.Helper()

	// Create a memory factory set for testing
	factorySet := memory.NewFactorySet()
	c.Assert(factorySet, qt.IsNotNil)

	testUserTemplate := models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: "test-tenant-id"},
		Email:               "test@example.com", Name: "Test User", IsActive: true,
	}
	must.Assert(testUserTemplate.SetPassword("Lantern-Pebble-42"))
	testUser := must.Must(factorySet.UserRegistry.Create(c.Context(), testUserTemplate))

	// Give the user a default group (valued in USD, via the helper's default)
	// so the RegistrySetMiddleware picks it up and the valuator sees the
	// group-scoped group currency.
	group := createTestGroupForUser(factorySet, testUser.TenantID, testUser.ID)

	// Get user+group-aware registry set
	registrySet := must.Must(factorySet.CreateUserRegistrySet(appctx.WithGroup(appctx.WithUser(c.Context(), testUser), group)))

	// Create a location
	location, err := registrySet.LocationRegistry.Create(c.Context(), models.Location{
		Name:    "Test Location",
		Address: "123 Test St",
	})
	c.Assert(err, qt.IsNil)

	// Create an area
	area, err := registrySet.AreaRegistry.Create(c.Context(), models.Area{
		Name:       "Test Area",
		LocationID: location.ID,
	})
	c.Assert(err, qt.IsNil)

	// Create a commodity
	_, err = registrySet.CommodityRegistry.Create(c.Context(), models.Commodity{
		Name:                   "Test Commodity",
		ShortName:              "TC",
		Type:                   models.CommodityTypeElectronics,
		AreaID:                 new(area.ID),
		Count:                  2,
		OriginalPrice:          new(decimal.NewFromFloat(100.00)),
		OriginalPriceCurrency:  "USD",
		ConvertedOriginalPrice: nil,
		CurrentPrice:           nil,
		Status:                 models.CommodityStatusInUse,
		Draft:                  false,
	})
	c.Assert(err, qt.IsNil)

	// A gift: reviewed, but nothing known about its price. It adds nothing
	// to the totals and is counted as unvalued.
	_, err = registrySet.CommodityRegistry.Create(c.Context(), models.Commodity{
		Name:                  "Gift",
		ShortName:             "Gift",
		Type:                  models.CommodityTypeOther,
		AreaID:                new(area.ID),
		Count:                 1,
		OriginalPriceCurrency: "USD",
		Status:                models.CommodityStatusInUse,
	})
	c.Assert(err, qt.IsNil)

	// A priced draft and a priced item that was sold: no total includes
	// them, and the response counts them so the UI can say why.
	_, err = registrySet.CommodityRegistry.Create(c.Context(), models.Commodity{
		Name:                  "Draft",
		ShortName:             "Draft",
		Type:                  models.CommodityTypeOther,
		AreaID:                new(area.ID),
		Count:                 1,
		OriginalPrice:         new(decimal.NewFromInt(120)),
		OriginalPriceCurrency: "USD",
		CurrentPrice:          new(decimal.NewFromInt(85)),
		Status:                models.CommodityStatusInUse,
		Draft:                 true,
	})
	c.Assert(err, qt.IsNil)
	_, err = registrySet.CommodityRegistry.Create(c.Context(), models.Commodity{
		Name:                  "Sold",
		ShortName:             "Sold",
		Type:                  models.CommodityTypeOther,
		AreaID:                new(area.ID),
		Count:                 1,
		OriginalPrice:         new(decimal.NewFromInt(50)),
		OriginalPriceCurrency: "USD",
		Status:                models.CommodityStatusSold,
		StatusDate:            models.ToPDate("2026-11-26"),
	})
	c.Assert(err, qt.IsNil)

	return factorySet, testUser
}

func TestValuesAPI_GetValues(t *testing.T) {
	c := qt.New(t)

	// Setup test data
	factorySet, testUser := setupValuesTestData(c)

	// Create a router with the values endpoint and required middleware
	r := chi.NewRouter()
	r.With(apiserver.RequireAuth(testJWTSecret, factorySet.UserRegistry, nil)).With(apiserver.RegistrySetMiddleware(factorySet)).Route("/values", apiserver.Values())

	// Test GET /values
	req := httptest.NewRequest("GET", "/values", nil)
	addTestUserAuthHeader(req, testUser.ID)
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)

	// Check response
	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Header().Get("Content-Type"), qt.Equals, "application/json")

	// Parse response
	var response jsonapi.ValueResponse
	err := json.Unmarshal(w.Body.Bytes(), &response)
	c.Assert(err, qt.IsNil)

	// Check global total
	expectedTotal := decimal.NewFromFloat(100.00) // Price already represents total value for all items
	c.Assert(expectedTotal.Equal(response.Data.Attributes.GlobalTotal), qt.IsTrue,
		qt.Commentf("Expected global total to be %s, got %s", expectedTotal, response.Data.Attributes.GlobalTotal))
	c.Assert(response.Data.Attributes.ValuedCount, qt.Equals, 1)
	c.Assert(response.Data.Attributes.UnvaluedCount, qt.Equals, 1)
	c.Assert(w.Body.String(), qt.Contains, `"unvalued_count":1`)
	c.Assert(response.Data.Attributes.DraftCount, qt.Equals, 1)
	c.Assert(response.Data.Attributes.InactiveCount, qt.Equals, 1)
	c.Assert(w.Body.String(), qt.Contains, `"draft_count":1`)
	c.Assert(w.Body.String(), qt.Contains, `"inactive_count":1`)

	// Check location totals
	c.Assert(response.Data.Attributes.LocationTotals, qt.HasLen, 1)
	// Get the location ID
	registrySet := must.Must(factorySet.CreateUserRegistrySet(appctx.WithUser(c.Context(), testUser)))
	locations, err := registrySet.LocationRegistry.List(c.Context())
	c.Assert(err, qt.IsNil)
	var locationID string
	for _, loc := range locations {
		if loc.Name == "Test Location" {
			locationID = loc.ID
			break
		}
	}
	c.Assert(locationID, qt.Not(qt.Equals), "", qt.Commentf("Could not find Test Location"))

	// Check the location total
	var locationEntry *jsonapi.NamedTotal
	for i := range response.Data.Attributes.LocationTotals {
		if response.Data.Attributes.LocationTotals[i].ID == locationID {
			locationEntry = &response.Data.Attributes.LocationTotals[i]
			break
		}
	}
	c.Assert(locationEntry, qt.IsNotNil, qt.Commentf("Expected to find location with ID %s", locationID))
	c.Assert(locationEntry.Name, qt.Equals, "Test Location",
		qt.Commentf("Expected location entry to embed its name"))
	c.Assert(expectedTotal.Equal(locationEntry.Value), qt.IsTrue,
		qt.Commentf("Expected location total to be %s, got %s", expectedTotal, locationEntry.Value))
	c.Assert(locationEntry.UnvaluedCount, qt.Equals, 1)
	c.Assert(locationEntry.ValuedCount, qt.Equals, 1)
	c.Assert(locationEntry.DraftCount, qt.Equals, 1)
	c.Assert(locationEntry.InactiveCount, qt.Equals, 1)

	// Check area totals
	c.Assert(response.Data.Attributes.AreaTotals, qt.HasLen, 1)
	// Get the area ID
	areas, err := registrySet.AreaRegistry.List(c.Context())
	c.Assert(err, qt.IsNil)
	var areaID string
	for _, area := range areas {
		if area.Name == "Test Area" {
			areaID = area.ID
			break
		}
	}
	c.Assert(areaID, qt.Not(qt.Equals), "", qt.Commentf("Could not find Test Area"))

	// Check the area total
	var areaEntry *jsonapi.NamedTotal
	for i := range response.Data.Attributes.AreaTotals {
		if response.Data.Attributes.AreaTotals[i].ID == areaID {
			areaEntry = &response.Data.Attributes.AreaTotals[i]
			break
		}
	}
	c.Assert(areaEntry, qt.IsNotNil, qt.Commentf("Expected to find area with ID %s", areaID))
	c.Assert(areaEntry.Name, qt.Equals, "Test Area",
		qt.Commentf("Expected area entry to embed its name"))
	c.Assert(expectedTotal.Equal(areaEntry.Value), qt.IsTrue,
		qt.Commentf("Expected area total to be %s, got %s", expectedTotal, areaEntry.Value))
	c.Assert(areaEntry.UnvaluedCount, qt.Equals, 1)
	c.Assert(areaEntry.ValuedCount, qt.Equals, 1)
	c.Assert(areaEntry.DraftCount, qt.Equals, 1)
	c.Assert(areaEntry.InactiveCount, qt.Equals, 1)
	c.Assert(w.Body.String(), qt.Contains, `"valued_count":1,"draft_count":1,"inactive_count":1`)
}
