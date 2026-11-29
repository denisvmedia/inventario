package postgres_test

import (
	"slices"
	"strings"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"
	"github.com/shopspring/decimal"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
)

func TestCommodityRegistry_Create_HappyPath(t *testing.T) {
	testCases := []struct {
		name      string
		commodity models.Commodity
	}{
		{
			name: "valid commodity with minimal fields",
			commodity: models.Commodity{
				Name:                     "Test Commodity",
				ShortName:                "TC",
				Type:                     models.CommodityTypeElectronics,
				Count:                    1,
				OriginalPrice:            new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:    "USD",
				ConvertedOriginalPrice:   nil,
				CurrentPrice:             new(decimal.NewFromFloat(90.00)),
				Status:                   models.CommodityStatusInUse,
				PurchaseDate:             models.ToPDate("2023-01-01"),
				RegisteredDate:           models.ToPDate("2023-01-02"),
				LastModifiedDate:         models.ToPDate("2023-01-03"),
				Draft:                    false,
				TenantGroupAwareEntityID: models.WithTenantGroupAwareEntityID("commodity1", "test-tenant-id", "", "test-user-id"),
			},
		},
		{
			name: "valid commodity with all fields",
			commodity: models.Commodity{
				Name:                     "Complete Commodity",
				ShortName:                "CC",
				Type:                     models.CommodityTypeWhiteGoods,
				Count:                    2,
				OriginalPrice:            new(decimal.NewFromFloat(250.50)),
				OriginalPriceCurrency:    "EUR",
				ConvertedOriginalPrice:   new(decimal.NewFromFloat(275.00)),
				CurrentPrice:             new(decimal.NewFromFloat(200.00)),
				SerialNumber:             "SN123456",
				ExtraSerialNumbers:       []string{"SN654321", "SN789012"},
				PartNumbers:              []string{"P123", "P456"},
				Tags:                     []string{"tag1", "tag2", "tag3"},
				Status:                   models.CommodityStatusInUse,
				PurchaseDate:             models.ToPDate("2023-01-01"),
				RegisteredDate:           models.ToPDate("2023-01-02"),
				LastModifiedDate:         models.ToPDate("2023-01-03"),
				Comments:                 "Test comments",
				Draft:                    false,
				TenantGroupAwareEntityID: models.WithTenantGroupAwareEntityID("commodity2", "test-tenant-id", "", "test-user-id"),
			},
		},
		{
			name: "valid draft commodity",
			commodity: models.Commodity{
				Name:                     "Draft Commodity",
				ShortName:                "DC",
				Type:                     models.CommodityTypeOther,
				Count:                    1,
				Status:                   models.CommodityStatusInUse,
				Draft:                    true,
				TenantGroupAwareEntityID: models.WithTenantGroupAwareEntityID("commodity3", "test-tenant-id", "", "test-user-id"),
			},
		},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := appctx.WithUser(c.Context(), &models.User{
				TenantAwareEntityID: models.TenantAwareEntityID{
					EntityID: models.EntityID{ID: "test-user-id"},
					TenantID: "test-tenant-id",
				},
			})

			registrySet, cleanup := setupTestRegistrySet(t)
			defer cleanup()

			// Create test hierarchy
			location := createTestLocation(c, registrySet)
			area := createTestArea(c, registrySet, location.GetID())
			tc.commodity.AreaID = new(area.GetID())

			// Create commodity
			result, err := registrySet.CommodityRegistry.Create(ctx, tc.commodity)
			c.Assert(err, qt.IsNil)
			c.Assert(result, qt.IsNotNil)
			c.Assert(result.ID, qt.Not(qt.Equals), "")
			c.Assert(result.Name, qt.Equals, tc.commodity.Name)
			c.Assert(result.ShortName, qt.Equals, tc.commodity.ShortName)
			c.Assert(result.Type, qt.Equals, tc.commodity.Type)
			// AreaID is now a *string (issue #1986); compare the pointed-to
			// value, not pointer identity (the DB scan returns a fresh pointer).
			c.Assert(result.AreaID, qt.DeepEquals, tc.commodity.AreaID)
			c.Assert(result.Count, qt.Equals, tc.commodity.Count)
			c.Assert(result.Status, qt.Equals, tc.commodity.Status)
			c.Assert(result.Draft, qt.Equals, tc.commodity.Draft)
		})
	}
}

func TestCommodityRegistry_Create_UnhappyPath(t *testing.T) {
	// The commodity registry's Create enforces referential integrity (the
	// area must exist when set) but does NOT run model field validation —
	// that lives at the model layer (models/commodity_test.go) and the API
	// handler. Before area became optional (#1986), empty-name /
	// empty-short-name / zero-count cases here only "failed" as a side
	// effect of their zero-value (empty) area_id tripping the existence
	// check; with area optional those rows now insert successfully, so the
	// sole genuinely registry-rejected case is a non-existent area.
	testCases := []struct {
		name      string
		commodity models.Commodity
	}{
		{
			name: "non-existent area",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("non-existent-area"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "USD",
				ConvertedOriginalPrice: nil,
				CurrentPrice:           new(decimal.NewFromFloat(90.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
				Draft:                  false,
			},
		},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := appctx.WithUser(c.Context(), &models.User{
				TenantAwareEntityID: models.TenantAwareEntityID{
					EntityID: models.EntityID{ID: "test-user-id"},
					TenantID: "test-tenant-id",
				},
			})

			registrySet, cleanup := setupTestRegistrySet(t)
			defer cleanup()

			// For valid area ID tests, create test hierarchy. AreaID is now a
			// *string (issue #1986) — guard the nil case before dereferencing.
			if tc.commodity.AreaID != nil && *tc.commodity.AreaID != "" && *tc.commodity.AreaID != "non-existent-area" {
				location := createTestLocation(c, registrySet)
				area := createTestArea(c, registrySet, location.GetID())
				tc.commodity.AreaID = new(area.GetID())
			}

			// Attempt to create invalid commodity
			result, err := registrySet.CommodityRegistry.Create(ctx, tc.commodity)
			c.Assert(err, qt.IsNotNil)
			c.Assert(result, qt.IsNil)
		})
	}
}

func TestCommodityRegistry_Get_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Registry is already user-aware from setupTestRegistrySet

	// Create test hierarchy and commodity
	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.GetID())
	created := createTestCommodity(c, registrySet, area.GetID())

	// Get the commodity (registry is already user-aware)
	result, err := registrySet.CommodityRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)
	c.Assert(result.ID, qt.Equals, created.ID)
	c.Assert(result.Name, qt.Equals, created.Name)
	c.Assert(result.ShortName, qt.Equals, created.ShortName)
	c.Assert(result.Type, qt.Equals, created.Type)
	// AreaID is a *string (issue #1986); compare values, not pointer identity.
	c.Assert(result.AreaID, qt.DeepEquals, created.AreaID)
	c.Assert(result.Count, qt.Equals, created.Count)
	c.Assert(result.Status, qt.Equals, created.Status)
}

func TestCommodityRegistry_Get_UnhappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	testCases := []struct {
		name string
		id   string
	}{
		{
			name: "non-existent ID",
			id:   "non-existent-id",
		},
		{
			name: "empty ID",
			id:   "",
		},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := c.Context()

			result, err := registrySet.CommodityRegistry.Get(ctx, tc.id)
			c.Assert(err, qt.IsNotNil)
			c.Assert(result, qt.IsNil)
		})
	}
}

func TestCommodityRegistry_List_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Initially should be empty
	commodities, err := registrySet.CommodityRegistry.List(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(commodities, qt.HasLen, 0)

	// Create test hierarchy and commodities
	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.GetID())
	commodity1 := createTestCommodity(c, registrySet, area.GetID())
	commodity2 := createTestCommodity(c, registrySet, area.GetID())

	// List should now contain both commodities
	commodities, err = registrySet.CommodityRegistry.List(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(commodities, qt.HasLen, 2)

	// Verify the commodities are in the list
	commodityIDs := make(map[string]bool)
	for _, commodity := range commodities {
		commodityIDs[commodity.ID] = true
	}
	c.Assert(commodityIDs[commodity1.ID], qt.IsTrue)
	c.Assert(commodityIDs[commodity2.ID], qt.IsTrue)
}

func TestCommodityRegistry_List_SortedByPurchaseDate(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.GetID())

	// Create commodities with different purchase dates (out of order)
	makeCommodity := func(name, purchaseDate string) models.Commodity {
		c := models.Commodity{
			TenantGroupAwareEntityID: models.WithTenantGroupAwareEntityID("", "test-tenant-id", "", "test-user-id"),
			Name:                     name,
			ShortName:                name,
			Type:                     models.CommodityTypeElectronics,
			AreaID:                   new(area.GetID()),
			Count:                    1,
			OriginalPrice:            new(decimal.NewFromFloat(10)),
			OriginalPriceCurrency:    "USD",
			ConvertedOriginalPrice:   nil,
			CurrentPrice:             new(decimal.NewFromFloat(10)),
			Status:                   models.CommodityStatusInUse,
			Draft:                    false,
		}
		if purchaseDate != "" {
			c.PurchaseDate = models.ToPDate(models.Date(purchaseDate))
		}
		return c
	}

	_, err := registrySet.CommodityRegistry.Create(ctx, makeCommodity("older", "2021-06-15"))
	c.Assert(err, qt.IsNil)
	_, err = registrySet.CommodityRegistry.Create(ctx, makeCommodity("newest", "2023-12-01"))
	c.Assert(err, qt.IsNil)
	_, err = registrySet.CommodityRegistry.Create(ctx, makeCommodity("middle", "2022-03-20"))
	c.Assert(err, qt.IsNil)
	_, err = registrySet.CommodityRegistry.Create(ctx, makeCommodity("no_date", ""))
	c.Assert(err, qt.IsNil)

	commodities, err := registrySet.CommodityRegistry.List(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(commodities, qt.HasLen, 4)

	// Expect descending order: newest → middle → older → no_date (nil last)
	c.Assert(commodities[0].Name, qt.Equals, "newest")
	c.Assert(commodities[1].Name, qt.Equals, "middle")
	c.Assert(commodities[2].Name, qt.Equals, "older")
	c.Assert(commodities[3].Name, qt.Equals, "no_date")
	c.Assert(commodities[3].PurchaseDate, qt.IsNil)
}

func TestCommodityRegistry_Update_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Create test hierarchy and commodity
	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.GetID())
	created := createTestCommodity(c, registrySet, area.GetID())

	// Update the commodity
	created.Name = "Updated Commodity"
	created.ShortName = "UC"
	created.Comments = "Updated comments"

	result, err := registrySet.CommodityRegistry.Update(ctx, *created)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)
	c.Assert(result.ID, qt.Equals, created.ID)
	c.Assert(result.Name, qt.Equals, "Updated Commodity")
	c.Assert(result.ShortName, qt.Equals, "UC")
	c.Assert(result.Comments, qt.Equals, "Updated comments")
	// AreaID is a *string (issue #1986); compare values, not pointer identity.
	c.Assert(result.AreaID, qt.DeepEquals, created.AreaID)

	// Verify the update persisted
	retrieved, err := registrySet.CommodityRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(retrieved.Name, qt.Equals, "Updated Commodity")
	c.Assert(retrieved.ShortName, qt.Equals, "UC")
	c.Assert(retrieved.Comments, qt.Equals, "Updated comments")
}

// TestCommodityRegistry_Create_NilArea verifies a commodity can be created with
// no area (issue #1986): the existence check is skipped and the row persists
// with a nil AreaID.
func TestCommodityRegistry_Create_NilArea(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	users := must.Must(registrySet.UserRegistry.List(ctx))
	c.Assert(users, qt.Not(qt.HasLen), 0)
	seededUser := users[0]

	created, err := registrySet.CommodityRegistry.Create(ctx, models.Commodity{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
			TenantID:        seededUser.TenantID,
			CreatedByUserID: seededUser.ID,
		},
		Name:                   "Unassigned",
		ShortName:              "UA",
		Type:                   models.CommodityTypeElectronics,
		Count:                  1,
		OriginalPrice:          new(decimal.NewFromFloat(100.00)),
		OriginalPriceCurrency:  "USD",
		ConvertedOriginalPrice: nil,
		CurrentPrice:           new(decimal.NewFromFloat(90.00)),
		Status:                 models.CommodityStatusInUse,
		PurchaseDate:           models.ToPDate("2023-01-01"),
	})
	c.Assert(err, qt.IsNil)
	c.Assert(created.AreaID, qt.IsNil)

	retrieved := must.Must(registrySet.CommodityRegistry.Get(ctx, created.ID))
	c.Assert(retrieved.AreaID, qt.IsNil)
}

// TestCommodityRegistry_Update_UnassignArea verifies the un-assign path (issue
// #1986): updating an area-bound commodity to a nil AreaID clears the column.
func TestCommodityRegistry_Update_UnassignArea(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.GetID())
	created := createTestCommodity(c, registrySet, area.GetID())
	c.Assert(created.AreaID, qt.IsNotNil)

	created.AreaID = nil
	result, err := registrySet.CommodityRegistry.Update(ctx, *created)
	c.Assert(err, qt.IsNil)
	c.Assert(result.AreaID, qt.IsNil)

	retrieved := must.Must(registrySet.CommodityRegistry.Get(ctx, created.ID))
	c.Assert(retrieved.AreaID, qt.IsNil)
}

// TestCommodityRegistry_ListPaginated_Unassigned verifies the Unassigned filter
// (issue #1986) selects only area-less rows (area_id IS NULL), and that an
// explicit AreaID filter wins over Unassigned.
func TestCommodityRegistry_ListPaginated_Unassigned(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.GetID())
	filed := createTestCommodity(c, registrySet, area.GetID())

	users := must.Must(registrySet.UserRegistry.List(ctx))
	seededUser := users[0]
	loose := must.Must(registrySet.CommodityRegistry.Create(ctx, models.Commodity{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
			TenantID:        seededUser.TenantID,
			CreatedByUserID: seededUser.ID,
		},
		Name:                   "Loose",
		ShortName:              "LO",
		Type:                   models.CommodityTypeElectronics,
		Count:                  1,
		OriginalPrice:          new(decimal.NewFromFloat(100.00)),
		OriginalPriceCurrency:  "USD",
		ConvertedOriginalPrice: nil,
		CurrentPrice:           new(decimal.NewFromFloat(90.00)),
		Status:                 models.CommodityStatusInUse,
		PurchaseDate:           models.ToPDate("2023-01-01"),
	}))

	got, total, err := registrySet.CommodityRegistry.ListPaginated(ctx, 0, 100, registry.CommodityListOptions{Unassigned: true})
	c.Assert(err, qt.IsNil)
	c.Assert(total, qt.Equals, 1)
	c.Assert(got, qt.HasLen, 1)
	c.Assert(got[0].ID, qt.Equals, loose.ID)

	// AreaID wins over Unassigned when both are set.
	got, total, err = registrySet.CommodityRegistry.ListPaginated(ctx, 0, 100, registry.CommodityListOptions{AreaID: area.GetID(), Unassigned: true})
	c.Assert(err, qt.IsNil)
	c.Assert(total, qt.Equals, 1)
	c.Assert(got, qt.HasLen, 1)
	c.Assert(got[0].ID, qt.Equals, filed.ID)
}

// TestCommodityRegistry_ListIDs verifies that ListIDs selects the rows the
// same options select in ListPaginated, and stops at limit.
func TestCommodityRegistry_ListIDs(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.GetID())
	first := createTestCommodity(c, registrySet, area.GetID())
	second := createTestCommodity(c, registrySet, area.GetID())
	otherArea := createTestArea(c, registrySet, location.GetID())
	createTestCommodity(c, registrySet, otherArea.GetID())

	opts := registry.CommodityListOptions{AreaID: area.GetID()}
	ids, err := registrySet.CommodityRegistry.ListIDs(ctx, opts, 10)
	c.Assert(err, qt.IsNil)
	c.Assert(ids, qt.ContentEquals, []string{first.ID, second.ID})

	ids, err = registrySet.CommodityRegistry.ListIDs(ctx, opts, 1)
	c.Assert(err, qt.IsNil)
	c.Assert(ids, qt.HasLen, 1)

	ids, err = registrySet.CommodityRegistry.ListIDs(ctx, opts, 0)
	c.Assert(err, qt.IsNil)
	c.Assert(ids, qt.HasLen, 0)
}

func TestCommodityRegistry_Update_UnhappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	testCases := []struct {
		name      string
		commodity models.Commodity
	}{
		{
			name: "non-existent commodity",
			commodity: models.Commodity{
				TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{EntityID: models.EntityID{ID: "non-existent-id"}, TenantID: "test-tenant-id"},
				Name:                     "Test Commodity",
				ShortName:                "TC",
				Type:                     models.CommodityTypeElectronics,
				AreaID:                   new("some-area-id"),
				Count:                    1,
				OriginalPrice:            new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:    "USD",
				ConvertedOriginalPrice:   nil,
				CurrentPrice:             new(decimal.NewFromFloat(90.00)),
				Status:                   models.CommodityStatusInUse,
				PurchaseDate:             models.ToPDate("2023-01-01"),
				Draft:                    false,
			},
		},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := c.Context()

			result, err := registrySet.CommodityRegistry.Update(ctx, tc.commodity)
			c.Assert(err, qt.IsNotNil)
			c.Assert(result, qt.IsNil)
		})
	}
}

func TestCommodityRegistry_Delete_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Create test hierarchy and commodity
	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.GetID())
	created := createTestCommodity(c, registrySet, area.GetID())

	// Delete the commodity
	err := registrySet.CommodityRegistry.Delete(ctx, created.ID)
	c.Assert(err, qt.IsNil)

	// Verify the commodity is deleted
	result, err := registrySet.CommodityRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNotNil)
	c.Assert(result, qt.IsNil)
}

func TestCommodityRegistry_Delete_UnhappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	testCases := []struct {
		name string
		id   string
	}{
		{
			name: "non-existent ID",
			id:   "non-existent-id",
		},
		{
			name: "empty ID",
			id:   "",
		},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := c.Context()

			err := registrySet.CommodityRegistry.Delete(ctx, tc.id)
			c.Assert(err, qt.IsNotNil)
		})
	}
}

// TestCommodityRegistry_GetMany pins the batched primitive added for
// issue #1512. The handler-level test in apiserver/ asserts that the
// listGroupLoans path makes exactly one commodity-fetch round-trip — this
// test locks the registry contract that path depends on: arbitrary
// result order, missing/cross-scope ids dropped silently, duplicates
// collapsed, and empty input never opens a transaction.
func TestCommodityRegistry_GetMany(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.GetID())
	c1 := createTestCommodity(c, registrySet, area.GetID())
	c2 := createTestCommodity(c, registrySet, area.GetID())
	c3 := createTestCommodity(c, registrySet, area.GetID())

	c.Run("returns the requested rows; order is unspecified", func(c *qt.C) {
		got, err := registrySet.CommodityRegistry.GetMany(ctx, []string{c3.ID, c1.ID, c2.ID})
		c.Assert(err, qt.IsNil)
		c.Assert(got, qt.HasLen, 3)

		ids := make(map[string]struct{}, len(got))
		for _, com := range got {
			ids[com.ID] = struct{}{}
		}
		_, ok1 := ids[c1.ID]
		_, ok2 := ids[c2.ID]
		_, ok3 := ids[c3.ID]
		c.Assert(ok1, qt.IsTrue)
		c.Assert(ok2, qt.IsTrue)
		c.Assert(ok3, qt.IsTrue)
	})

	c.Run("empty ids returns nil and skips the round-trip", func(c *qt.C) {
		got, err := registrySet.CommodityRegistry.GetMany(ctx, nil)
		c.Assert(err, qt.IsNil)
		c.Assert(got, qt.IsNil)
	})

	c.Run("unknown ids are dropped silently", func(c *qt.C) {
		got, err := registrySet.CommodityRegistry.GetMany(ctx, []string{c1.ID, "00000000-0000-0000-0000-000000000000"})
		c.Assert(err, qt.IsNil)
		c.Assert(got, qt.HasLen, 1)
		c.Assert(got[0].ID, qt.Equals, c1.ID)
	})

	c.Run("duplicate ids collapse to one result", func(c *qt.C) {
		got, err := registrySet.CommodityRegistry.GetMany(ctx, []string{c2.ID, c2.ID, c2.ID})
		c.Assert(err, qt.IsNil)
		c.Assert(got, qt.HasLen, 1)
		c.Assert(got[0].ID, qt.Equals, c2.ID)
	})
}

func TestCommodityRegistry_Count_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Initially should be 0
	count, err := registrySet.CommodityRegistry.Count(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(count, qt.Equals, 0)

	// Create test hierarchy and commodities
	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.GetID())
	createTestCommodity(c, registrySet, area.GetID())
	createTestCommodity(c, registrySet, area.GetID())

	// Count should now be 2
	count, err = registrySet.CommodityRegistry.Count(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(count, qt.Equals, 2)
}

// distinctCommodity returns an item whose columns hold values no other column
// of the row holds, so a read that scans a column into the wrong field cannot
// come back equal to the stored row. The seller and cover file stay unset
// (each needs a row of its own), and Create clears the acquisition pair.
func distinctCommodity(c *qt.C, name, areaID string) models.Commodity {
	c.Helper()
	manual, err := models.URLParse("https://example.com/manuals/" + name)
	c.Assert(err, qt.IsNil)

	return models.Commodity{
		Name:                   name,
		ShortName:              "short " + name,
		Brand:                  "brand of " + name,
		Model:                  "model of " + name,
		Type:                   models.CommodityTypeEquipment,
		AreaID:                 new(areaID),
		Count:                  3,
		OriginalPrice:          new(decimal.RequireFromString("250.50")),
		OriginalPriceCurrency:  "EUR",
		ConvertedOriginalPrice: new(decimal.RequireFromString("275.25")),
		CurrentPrice:           new(decimal.RequireFromString("199.99")),
		SerialNumber:           "serial of " + name,
		ExtraSerialNumbers:     []string{"extra-serial-1", "extra-serial-2"},
		PartNumbers:            []string{"part-1", "part-2"},
		Tags:                   []string{"workshop", "power-tools"},
		Status:                 models.CommodityStatusSold,
		StatusDate:             models.ToPDate("2024-10-11"),
		StatusNote:             "status note of " + name,
		SalePrice:              new(decimal.RequireFromString("120.75")),
		PurchaseDate:           models.ToPDate("2023-04-05"),
		RegisteredDate:         models.ToPDate("2023-04-06"),
		LastModifiedDate:       models.ToPDate("2023-04-07"),
		URLs:                   models.ValuerSlice[*models.URL]{manual},
		Comments:               "comments on " + name,
		WarrantyExpiresAt:      models.ToPDate("2027-08-09"),
		WarrantyNotes:          "warranty notes of " + name,
	}
}

// createDistinctCommodity stores seed and returns the row as Get reads it back,
// after checking that the stored row holds the seeded values.
func createDistinctCommodity(c *qt.C, set *registry.Set, seed models.Commodity) *models.Commodity {
	c.Helper()
	ctx := c.Context()

	created, err := set.CommodityRegistry.Create(ctx, seed)
	c.Assert(err, qt.IsNil)
	stored, err := set.CommodityRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)

	c.Assert(stored.Name, qt.Equals, seed.Name)
	c.Assert(stored.ShortName, qt.Equals, seed.ShortName)
	c.Assert(stored.Brand, qt.Equals, seed.Brand)
	c.Assert(stored.Model, qt.Equals, seed.Model)
	c.Assert(stored.Type, qt.Equals, seed.Type)
	c.Assert(stored.AreaID, qt.DeepEquals, seed.AreaID)
	c.Assert(stored.Count, qt.Equals, seed.Count)
	c.Assert(stored.OriginalPriceCurrency, qt.Equals, seed.OriginalPriceCurrency)
	c.Assert(stored.OriginalPrice.String(), qt.Equals, seed.OriginalPrice.String())
	c.Assert(stored.ConvertedOriginalPrice.String(), qt.Equals, seed.ConvertedOriginalPrice.String())
	c.Assert(stored.CurrentPrice.String(), qt.Equals, seed.CurrentPrice.String())
	c.Assert(stored.SerialNumber, qt.Equals, seed.SerialNumber)
	c.Assert(stored.ExtraSerialNumbers, qt.DeepEquals, seed.ExtraSerialNumbers)
	c.Assert(stored.PartNumbers, qt.DeepEquals, seed.PartNumbers)
	c.Assert(stored.Tags, qt.DeepEquals, seed.Tags)
	c.Assert(stored.Status, qt.Equals, seed.Status)
	c.Assert(stored.StatusDate, qt.DeepEquals, seed.StatusDate)
	c.Assert(stored.StatusNote, qt.Equals, seed.StatusNote)
	c.Assert(stored.SalePrice.String(), qt.Equals, seed.SalePrice.String())
	c.Assert(stored.PurchaseDate, qt.DeepEquals, seed.PurchaseDate)
	c.Assert(stored.RegisteredDate, qt.DeepEquals, seed.RegisteredDate)
	c.Assert(stored.LastModifiedDate, qt.DeepEquals, seed.LastModifiedDate)
	c.Assert(stored.URLs, qt.HasLen, 1)
	c.Assert(stored.URLs[0].String(), qt.Equals, seed.URLs[0].String())
	c.Assert(stored.Comments, qt.Equals, seed.Comments)
	c.Assert(stored.WarrantyExpiresAt, qt.DeepEquals, seed.WarrantyExpiresAt)
	c.Assert(stored.WarrantyNotes, qt.Equals, seed.WarrantyNotes)
	c.Assert(stored.Draft, qt.Equals, seed.Draft)

	return stored
}

// TestCommodityRegistry_GetByName reads items by name. The returned row must
// equal the stored one field by field. An item in Trash and an item of another
// group are not found, even under the same name.
func TestCommodityRegistry_GetByName(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	user := getTestUser(c, registrySet)
	ctx := appctx.WithUser(c.Context(), user)

	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.ID)

	// The trashed copy is written first, so a read that ignored deleted_at
	// would most likely return it.
	trashedTwin := createDistinctCommodity(c, registrySet, distinctCommodity(c, "Cordless drill", area.ID))
	_, err := registrySet.CommodityRegistry.Trash(ctx, trashedTwin.ID, user.ID, time.Now())
	c.Assert(err, qt.IsNil)
	drill := createDistinctCommodity(c, registrySet, distinctCommodity(c, "Cordless drill", area.ID))
	saw := createDistinctCommodity(c, registrySet, distinctCommodity(c, "Circular saw", area.ID))
	onlyTrashed := createDistinctCommodity(c, registrySet, distinctCommodity(c, "Belt sander", area.ID))
	_, err = registrySet.CommodityRegistry.Trash(ctx, onlyTrashed.ID, user.ID, time.Now())
	c.Assert(err, qt.IsNil)

	setB, _ := newSecondGroupSet(t, user)
	locationB, err := setB.LocationRegistry.Create(ctx, models.Location{Name: "Group B location"})
	c.Assert(err, qt.IsNil)
	areaB, err := setB.AreaRegistry.Create(ctx, models.Area{Name: "Group B area", LocationID: locationB.ID})
	c.Assert(err, qt.IsNil)
	createDistinctCommodity(c, setB, distinctCommodity(c, "Angle grinder", areaB.ID))

	// GetByName is on the PostgreSQL type, not on registry.CommodityRegistry.
	byName, ok := registrySet.CommodityRegistry.(*postgres.CommodityRegistry)
	c.Assert(ok, qt.IsTrue)

	t.Run("found", func(t *testing.T) {
		testCases := []struct {
			name string
			want *models.Commodity
		}{
			{name: "live item whose twin is in Trash", want: drill},
			{name: "item with a unique name", want: saw},
		}
		for _, tc := range testCases {
			t.Run(tc.name, func(t *testing.T) {
				c := qt.New(t)
				got, err := byName.GetByName(ctx, tc.want.Name)
				c.Assert(err, qt.IsNil)
				c.Assert(got, qt.DeepEquals, tc.want)
			})
		}
	})

	t.Run("not found", func(t *testing.T) {
		testCases := []struct {
			name     string
			itemName string
		}{
			{name: "only in Trash", itemName: "Belt sander"},
			{name: "only in another group", itemName: "Angle grinder"},
			{name: "no such item", itemName: "Hammer"},
		}
		for _, tc := range testCases {
			t.Run(tc.name, func(t *testing.T) {
				c := qt.New(t)
				got, err := byName.GetByName(ctx, tc.itemName)
				c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
				c.Assert(got, qt.IsNil)
			})
		}
	})
}

// TestCommodityRegistry_ListByGroup lists a group's items in service mode, as
// the currency-migration worker does, where no RLS context narrows the rows:
// the tenant_id and group_id filter alone keeps another group's item out.
// Drafts and items in Trash are part of the group and come back too. Every
// row must equal the stored one field by field.
func TestCommodityRegistry_ListByGroup(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	user := getTestUser(c, registrySet)
	ctx := appctx.WithUser(c.Context(), user)
	groupA := getTestGroupID(c, registrySet, user)

	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.ID)
	live := createDistinctCommodity(c, registrySet, distinctCommodity(c, "Lawn mower", area.ID))
	draftSeed := distinctCommodity(c, "Leaf blower", area.ID)
	draftSeed.Draft = true
	draft := createDistinctCommodity(c, registrySet, draftSeed)
	trashedSeed := createDistinctCommodity(c, registrySet, distinctCommodity(c, "Hedge trimmer", area.ID))
	_, err := registrySet.CommodityRegistry.Trash(ctx, trashedSeed.ID, user.ID, time.Now())
	c.Assert(err, qt.IsNil)
	trashed, err := registrySet.CommodityRegistry.GetTrashed(ctx, trashedSeed.ID)
	c.Assert(err, qt.IsNil)

	setB, groupB := newSecondGroupSet(t, user)
	locationB, err := setB.LocationRegistry.Create(ctx, models.Location{Name: "Group B location"})
	c.Assert(err, qt.IsNil)
	areaB, err := setB.AreaRegistry.Create(ctx, models.Area{Name: "Group B area", LocationID: locationB.ID})
	c.Assert(err, qt.IsNil)
	other := createDistinctCommodity(c, setB, distinctCommodity(c, "Snow blower", areaB.ID))

	service := testFactorySet(t).CommodityRegistryFactory.CreateServiceRegistry()

	testCases := []struct {
		name    string
		groupID string
		want    []*models.Commodity
	}{
		{name: "group A", groupID: groupA, want: []*models.Commodity{live, draft, trashed}},
		{name: "group B", groupID: groupB, want: []*models.Commodity{other}},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			want := slices.Clone(tc.want)
			slices.SortFunc(want, func(a, b *models.Commodity) int { return strings.Compare(a.ID, b.ID) })

			got, err := service.ListByGroup(c.Context(), user.TenantID, tc.groupID)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.DeepEquals, want)
		})
	}
}
