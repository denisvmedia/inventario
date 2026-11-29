package postgres_test

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/postgres"
)

func TestAreaRegistry_Create_HappyPath(t *testing.T) {
	testCases := []struct {
		name string
		area models.Area
	}{
		{
			name: "valid area with all fields",
			area: models.Area{
				Name: "Main Storage",
				// Note: ID will be generated server-side for security
			},
		},
		{
			name: "valid area with minimal fields",
			area: models.Area{
				Name: "Secondary Storage",
				// Note: ID will be generated server-side for security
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
			c.Cleanup(cleanup)

			// Create a test location first
			location := createTestLocation(c, registrySet)
			tc.area.LocationID = location.GetID()

			// Create area (registry is already user-aware from setupTestRegistrySet)
			result, err := registrySet.AreaRegistry.Create(ctx, tc.area)
			c.Assert(err, qt.IsNil)
			c.Assert(result, qt.IsNotNil)
			c.Assert(result.ID, qt.Not(qt.Equals), "")
			c.Assert(result.Name, qt.Equals, tc.area.Name)
			c.Assert(result.LocationID, qt.Equals, tc.area.LocationID)
		})
	}
}

func TestAreaRegistry_Create_UnhappyPath(t *testing.T) {
	testCases := []struct {
		name string
		area models.Area
	}{
		{
			name: "empty name",
			area: models.Area{
				Name: "",
			},
		},
		{
			name: "empty location ID",
			area: models.Area{
				Name:       "Test Area",
				LocationID: "",
			},
		},
		{
			name: "non-existent location",
			area: models.Area{
				Name:       "Test Area",
				LocationID: "non-existent-location",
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

			// For the non-existent location test, we don't need to create a location
			// For other tests, create a location if LocationID is not empty
			if tc.area.LocationID != "" && tc.area.LocationID != "non-existent-location" {
				location := createTestLocation(c, registrySet)
				tc.area.LocationID = location.GetID()
			}

			result, err := registrySet.AreaRegistry.Create(ctx, tc.area)
			c.Assert(err, qt.IsNotNil)
			c.Assert(result, qt.IsNil)
		})
	}
}

func TestAreaRegistry_Get_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Create a test location and area
	location := createTestLocation(c, registrySet)
	created := createTestArea(c, registrySet, location.ID)

	// Get the area
	result, err := registrySet.AreaRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)
	c.Assert(result.ID, qt.Equals, created.ID)
	c.Assert(result.Name, qt.Equals, created.Name)
	c.Assert(result.LocationID, qt.Equals, created.LocationID)
}

func TestAreaRegistry_Get_UnhappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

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

			result, err := registrySet.AreaRegistry.Get(ctx, tc.id)
			c.Assert(err, qt.IsNotNil)
			c.Assert(result, qt.IsNil)
		})
	}
}

func TestAreaRegistry_List_HappyPath(t *testing.T) {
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
	areas, err := registrySet.AreaRegistry.List(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(areas, qt.HasLen, 0)

	// Create test location and areas
	location := createTestLocation(c, registrySet)
	area1 := createTestArea(c, registrySet, location.ID)
	area2 := createTestArea(c, registrySet, location.ID)

	// List should now contain both areas
	areas, err = registrySet.AreaRegistry.List(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(areas, qt.HasLen, 2)

	// Verify the areas are in the list
	areaIDs := make(map[string]bool)
	for _, area := range areas {
		areaIDs[area.ID] = true
	}
	c.Assert(areaIDs[area1.ID], qt.IsTrue)
	c.Assert(areaIDs[area2.ID], qt.IsTrue)
}

func TestAreaRegistry_Update_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Create test location and area
	location := createTestLocation(c, registrySet)
	created := createTestArea(c, registrySet, location.ID)

	// Update the area
	created.Name = "Updated Area"

	result, err := registrySet.AreaRegistry.Update(ctx, *created)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)
	c.Assert(result.ID, qt.Equals, created.ID)
	c.Assert(result.Name, qt.Equals, "Updated Area")
	c.Assert(result.LocationID, qt.Equals, created.LocationID)

	// Verify the update persisted
	retrieved, err := registrySet.AreaRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(retrieved.Name, qt.Equals, "Updated Area")
	c.Assert(retrieved.LocationID, qt.Equals, created.LocationID)
}

func TestAreaRegistry_Update_UnhappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	testCases := []struct {
		name string
		area models.Area
	}{
		{
			name: "non-existent area",
			area: models.Area{
				TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{EntityID: models.EntityID{ID: "non-existent-id"}, TenantID: "test-tenant-id"},
				Name:                     "Test Area",
				LocationID:               "some-location-id",
			},
		},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)

			result, err := registrySet.AreaRegistry.Update(ctx, tc.area)
			c.Assert(err, qt.IsNotNil)
			c.Assert(result, qt.IsNil)
		})
	}
}

func TestAreaRegistry_Delete_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := c.Context()
	ctx = appctx.WithUser(ctx, &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Create test location and area
	location := createTestLocation(c, registrySet)
	created := createTestArea(c, registrySet, location.ID)

	// Delete the area
	err := registrySet.AreaRegistry.Delete(ctx, created.ID)
	c.Assert(err, qt.IsNil)

	// Verify the area is deleted
	result, err := registrySet.AreaRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNotNil)
	c.Assert(result, qt.IsNil)
}

func TestAreaRegistry_Delete_UnhappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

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

			err := registrySet.AreaRegistry.Delete(ctx, tc.id)
			c.Assert(err, qt.IsNotNil)
		})
	}
}

func TestAreaRegistry_Delete_WithCommodities_UnhappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Create test hierarchy
	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.ID)
	commodity := createTestCommodity(c, registrySet, area.ID)

	// Commodity is automatically linked to area via area_id field
	// Try to delete the area - should fail because it has commodities
	err := registrySet.AreaRegistry.Delete(ctx, area.ID)
	c.Assert(err, qt.IsNotNil)

	// Verify the area still exists
	result, err := registrySet.AreaRegistry.Get(ctx, area.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)

	// Verify the commodity still exists
	_ = commodity // commodity is created but we don't need to verify it here
}

func TestAreaRegistry_Count_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := c.Context()
	ctx = appctx.WithUser(ctx, &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Initially should be 0
	count, err := registrySet.AreaRegistry.Count(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(count, qt.Equals, 0)

	// Create test location and areas
	location := createTestLocation(c, registrySet)
	createTestArea(c, registrySet, location.ID)
	createTestArea(c, registrySet, location.ID)

	// Count should now be 2
	count, err = registrySet.AreaRegistry.Count(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(count, qt.Equals, 2)
}

func TestAreaRegistry_GetCommodities_WithCreatedCommodity_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := c.Context()
	ctx = appctx.WithUser(ctx, &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Create test hierarchy
	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.ID)
	commodity := createTestCommodity(c, registrySet, area.ID)

	// Commodity is automatically linked to area via area_id field
	// Verify the commodity is linked
	commodities, err := registrySet.AreaRegistry.GetCommodities(ctx, area.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(commodities, qt.HasLen, 1)
	c.Assert(commodities[0], qt.Equals, commodity.ID)
}

func TestAreaRegistry_GetCommodities_WithInvalidArea_UnhappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	testCases := []struct {
		name   string
		areaID string
	}{
		{
			name:   "non-existent area",
			areaID: "non-existent-area",
		},
		{
			name:   "empty area ID",
			areaID: "",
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

			commodities, err := registrySet.AreaRegistry.GetCommodities(ctx, tc.areaID)
			c.Assert(err, qt.IsNotNil)
			c.Assert(commodities, qt.IsNil)
		})
	}
}

func TestAreaRegistry_GetCommodities_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Create test hierarchy
	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.ID)

	// Initially should have no commodities
	commodities, err := registrySet.AreaRegistry.GetCommodities(ctx, area.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(commodities, qt.HasLen, 0)

	// Create commodities (they are automatically linked via area_id)
	commodity1 := createTestCommodity(c, registrySet, area.ID)
	commodity2 := createTestCommodity(c, registrySet, area.ID)

	// Should now have 2 commodities
	commodities, err = registrySet.AreaRegistry.GetCommodities(ctx, area.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(commodities, qt.HasLen, 2)

	// Verify the commodity IDs are correct
	commodityIDs := make(map[string]bool)
	for _, commodityID := range commodities {
		commodityIDs[commodityID] = true
	}
	c.Assert(commodityIDs[commodity1.ID], qt.IsTrue)
	c.Assert(commodityIDs[commodity2.ID], qt.IsTrue)
}

func TestAreaRegistry_GetCommodities_EmptyArea_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := appctx.WithUser(c.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Create test hierarchy
	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.ID)

	// Should have no commodities initially
	commodities, err := registrySet.AreaRegistry.GetCommodities(ctx, area.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(commodities, qt.HasLen, 0)
}

// TestAreaRegistry_SearchByName runs the name search against PostgreSQL. The
// match is a case-insensitive substring, the rows come back ordered by name,
// and RLS keeps another group's matching area out. Each returned area must
// equal the stored row field by field, so a column scanned into the wrong
// field fails the test.
func TestAreaRegistry_SearchByName(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	user := getTestUser(c, registrySet)
	ctx := appctx.WithUser(c.Context(), user)

	location := createTestLocation(c, registrySet)
	seeds := []models.Area{
		{Name: "Kitchen Shelf", LocationID: location.ID, Icon: "utensils"},
		{Name: "Garage shelf", LocationID: location.ID, Icon: "warehouse"},
		{Name: "Attic", LocationID: location.ID, Icon: "box"},
	}
	stored := make(map[string]*models.Area, len(seeds))
	for _, seed := range seeds {
		created, err := registrySet.AreaRegistry.Create(ctx, seed)
		c.Assert(err, qt.IsNil)
		got, err := registrySet.AreaRegistry.Get(ctx, created.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(got.Name, qt.Equals, seed.Name)
		c.Assert(got.LocationID, qt.Equals, seed.LocationID)
		c.Assert(got.Icon, qt.Equals, seed.Icon)
		c.Assert(got.TenantID, qt.Equals, user.TenantID)
		c.Assert(got.CreatedByUserID, qt.Equals, user.ID)
		stored[seed.Name] = got
	}

	setB, _ := newSecondGroupSet(t, user)
	locationB, err := setB.LocationRegistry.Create(ctx, models.Location{Name: "Group B location"})
	c.Assert(err, qt.IsNil)
	_, err = setB.AreaRegistry.Create(ctx, models.Area{Name: "Shelf of group B", LocationID: locationB.ID, Icon: "box"})
	c.Assert(err, qt.IsNil)

	// SearchByName is on the PostgreSQL type, not on registry.AreaRegistry.
	search, ok := registrySet.AreaRegistry.(*postgres.AreaRegistry)
	c.Assert(ok, qt.IsTrue)

	testCases := []struct {
		name  string
		query string
		want  []string
	}{
		{name: "case-insensitive substring, ordered by name", query: "SHELF", want: []string{"Garage shelf", "Kitchen Shelf"}},
		{name: "one match", query: "atti", want: []string{"Attic"}},
		{name: "no match", query: "cellar"},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			want := make([]*models.Area, 0, len(tc.want))
			for _, name := range tc.want {
				want = append(want, stored[name])
			}

			got, err := search.SearchByName(ctx, tc.query)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.HasLen, len(want))
			for i := range want {
				c.Assert(got[i], qt.DeepEquals, want[i])
			}
		})
	}
}
