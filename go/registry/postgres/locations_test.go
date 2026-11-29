package postgres_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/postgres"
)

func TestLocationRegistry_Create_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	testCases := []struct {
		name     string
		location models.Location
	}{
		{
			name: "valid location with all fields",
			location: models.Location{
				Name:    "Main Office",
				Address: "123 Business Street",
				// Note: ID will be generated server-side for security
			},
		},
		{
			name: "valid location with minimal fields",
			location: models.Location{
				Name:    "Warehouse",
				Address: "456 Storage Ave",
				// Note: ID will be generated server-side for security
			},
		},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()

			// Get the test user and set user context
			testUser := getTestUser(c, registrySet)
			ctx = appctx.WithUser(ctx, testUser)

			// Registry is already user-aware from setupTestRegistrySet
			result, err := registrySet.LocationRegistry.Create(ctx, tc.location)
			c.Assert(err, qt.IsNil)
			c.Assert(result, qt.IsNotNil)
			c.Assert(result.ID, qt.Not(qt.Equals), "")
			c.Assert(result.Name, qt.Equals, tc.location.Name)
			c.Assert(result.Address, qt.Equals, tc.location.Address)
		})
	}
}

func TestLocationRegistry_Create_UnhappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	testCases := []struct {
		name     string
		location models.Location
	}{
		{
			name: "empty name",
			location: models.Location{
				Name:    "",
				Address: "123 Test Street",
			},
		},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()
			ctx = appctx.WithUser(ctx, &models.User{
				TenantAwareEntityID: models.TenantAwareEntityID{
					EntityID: models.EntityID{ID: "test-user-id"},
					TenantID: "test-tenant-id",
				},
			})

			// Registry is already user-aware from setupTestRegistrySet

			result, err := registrySet.LocationRegistry.Create(ctx, tc.location)
			c.Assert(err, qt.IsNotNil)
			c.Assert(result, qt.IsNil)
		})
	}
}

func TestLocationRegistry_Get_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := context.Background()
	ctx = appctx.WithUser(ctx, &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Registry is already user-aware from setupTestRegistrySet

	// Create a test location
	created := createTestLocation(c, registrySet)

	// Get the location
	result, err := registrySet.LocationRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)
	c.Assert(result.ID, qt.Equals, created.ID)
	c.Assert(result.Name, qt.Equals, created.Name)
	c.Assert(result.Address, qt.Equals, created.Address)
}

func TestLocationRegistry_Get_UnhappyPath(t *testing.T) {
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
			ctx := context.Background()
			ctx = appctx.WithUser(ctx, &models.User{
				TenantAwareEntityID: models.TenantAwareEntityID{
					EntityID: models.EntityID{ID: "test-user-id"},
					TenantID: "test-tenant-id",
				},
			})

			// Registry is already user-aware from setupTestRegistrySet

			result, err := registrySet.LocationRegistry.Get(ctx, tc.id)
			c.Assert(err, qt.IsNotNil)
			c.Assert(result, qt.IsNil)
		})
	}
}

func TestLocationRegistry_List_HappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := context.Background()
	ctx = appctx.WithUser(ctx, &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "test-user-id"},
			TenantID: "test-tenant-id",
		},
	})

	// Registry is already user-aware from setupTestRegistrySet

	// Initially should be empty
	locations, err := registrySet.LocationRegistry.List(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(locations, qt.HasLen, 0)

	// Create test locations
	location1 := createTestLocation(c, registrySet)
	location2 := createTestLocation(c, registrySet)

	// List should now contain both locations
	locations, err = registrySet.LocationRegistry.List(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(locations, qt.HasLen, 2)

	// Verify the locations are in the list
	locationIDs := make(map[string]bool)
	for _, loc := range locations {
		locationIDs[loc.ID] = true
	}
	c.Assert(locationIDs[location1.ID], qt.IsTrue)
	c.Assert(locationIDs[location2.ID], qt.IsTrue)
}

func TestLocationRegistry_Update_HappyPath(t *testing.T) {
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

	// Registry is already user-aware from setupTestRegistrySet

	// Create a test location
	created := createTestLocation(c, registrySet)

	// Update the location
	created.Name = "Updated Location"
	created.Address = "Updated Address"

	result, err := registrySet.LocationRegistry.Update(ctx, *created)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)
	c.Assert(result.ID, qt.Equals, created.ID)
	c.Assert(result.Name, qt.Equals, "Updated Location")
	c.Assert(result.Address, qt.Equals, "Updated Address")

	// Verify the update persisted
	retrieved, err := registrySet.LocationRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(retrieved.Name, qt.Equals, "Updated Location")
	c.Assert(retrieved.Address, qt.Equals, "Updated Address")
}

func TestLocationRegistry_Update_UnhappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	testCases := []struct {
		name     string
		location models.Location
	}{
		{
			name: "non-existent location",
			location: models.Location{
				TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{EntityID: models.EntityID{ID: "non-existent-id"}, TenantID: "test-tenant-id"},
				Name:                     "Test Location",
				Address:                  "Test Address",
			},
		},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := c.Context()
			ctx = appctx.WithUser(ctx, &models.User{
				TenantAwareEntityID: models.TenantAwareEntityID{
					EntityID: models.EntityID{ID: "test-user-id"},
					TenantID: "test-tenant-id",
				},
			})

			// Registry is already user-aware from setupTestRegistrySet

			result, err := registrySet.LocationRegistry.Update(ctx, tc.location)
			c.Assert(err, qt.IsNotNil)
			c.Assert(result, qt.IsNil)
		})
	}
}

func TestLocationRegistry_Delete_HappyPath(t *testing.T) {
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

	// Registry is already user-aware from setupTestRegistrySet

	// Create a test location
	created := createTestLocation(c, registrySet)

	// Delete the location
	err := registrySet.LocationRegistry.Delete(ctx, created.ID)
	c.Assert(err, qt.IsNil)

	// Verify the location is deleted
	result, err := registrySet.LocationRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNotNil)
	c.Assert(result, qt.IsNil)
}

func TestLocationRegistry_Delete_UnhappyPath(t *testing.T) {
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
			ctx = appctx.WithUser(ctx, &models.User{
				TenantAwareEntityID: models.TenantAwareEntityID{
					EntityID: models.EntityID{ID: "test-user-id"},
					TenantID: "test-tenant-id",
				},
			})

			// Registry is already user-aware from setupTestRegistrySet

			err := registrySet.LocationRegistry.Delete(ctx, tc.id)
			c.Assert(err, qt.IsNotNil)
		})
	}
}

func TestLocationRegistry_Delete_WithAreas_UnhappyPath(t *testing.T) {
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

	// Registry is already user-aware from setupTestRegistrySet

	// Registry is already user-aware from setupTestRegistrySet

	// Create a test location
	location := createTestLocation(c, registrySet)

	// Create an area in the location (area is automatically linked via location_id)
	area := createTestArea(c, registrySet, location.ID)

	// Try to delete the location - should fail because it has areas
	err := registrySet.LocationRegistry.Delete(ctx, location.ID)
	c.Assert(err, qt.IsNotNil)

	// Verify the location still exists
	result, err := registrySet.LocationRegistry.Get(ctx, location.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)

	// Verify the area still exists
	areaResult, err := registrySet.AreaRegistry.Get(ctx, area.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(areaResult, qt.IsNotNil)
}

func TestLocationRegistry_Count_HappyPath(t *testing.T) {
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

	// Registry is already user-aware from setupTestRegistrySet

	// Initially should be 0
	count, err := registrySet.LocationRegistry.Count(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(count, qt.Equals, 0)

	// Create test locations
	createTestLocation(c, registrySet)
	createTestLocation(c, registrySet)

	// Count should now be 2
	count, err = registrySet.LocationRegistry.Count(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(count, qt.Equals, 2)
}

func TestLocationRegistry_GetAreas_WithCreatedArea_HappyPath(t *testing.T) {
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

	// Create a test location and area
	location := createTestLocation(c, registrySet)
	area := createTestArea(c, registrySet, location.ID)

	// Registry is already user-aware from setupTestRegistrySet

	// Verify the area is automatically linked to the location
	areas, err := registrySet.LocationRegistry.GetAreas(ctx, location.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(areas, qt.HasLen, 1)
	c.Assert(areas[0], qt.Equals, area.ID)
}

func TestLocationRegistry_GetAreas_WithInvalidLocation_UnhappyPath(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	testCases := []struct {
		name       string
		locationID string
	}{
		{
			name:       "non-existent location",
			locationID: "non-existent-location",
		},
		{
			name:       "empty location ID",
			locationID: "",
		},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := c.Context()
			ctx = appctx.WithUser(ctx, &models.User{
				TenantAwareEntityID: models.TenantAwareEntityID{
					EntityID: models.EntityID{ID: "test-user-id"},
					TenantID: "test-tenant-id",
				},
			})

			// Registry is already user-aware from setupTestRegistrySet

			areas, err := registrySet.LocationRegistry.GetAreas(ctx, tc.locationID)
			c.Assert(err, qt.IsNotNil)
			c.Assert(areas, qt.IsNil)
		})
	}
}

func TestLocationRegistry_GetAreas_HappyPath(t *testing.T) {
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

	// Create a test location
	location := createTestLocation(c, registrySet)

	// Registry is already user-aware from setupTestRegistrySet

	// Initially should have no areas
	areas, err := registrySet.LocationRegistry.GetAreas(ctx, location.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(areas, qt.HasLen, 0)

	// Create areas (they are automatically linked via location_id)
	area1 := createTestArea(c, registrySet, location.ID)
	area2 := createTestArea(c, registrySet, location.ID)

	// Should now have 2 areas
	areas, err = registrySet.LocationRegistry.GetAreas(ctx, location.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(areas, qt.HasLen, 2)

	// Verify the area IDs are correct
	areaIDs := make(map[string]bool)
	for _, areaID := range areas {
		areaIDs[areaID] = true
	}
	c.Assert(areaIDs[area1.ID], qt.IsTrue)
	c.Assert(areaIDs[area2.ID], qt.IsTrue)
}

func TestLocationRegistry_GetAreas_EmptyLocation_HappyPath(t *testing.T) {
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

	// Create a test location
	location := createTestLocation(c, registrySet)

	// Registry is already user-aware from setupTestRegistrySet

	// Should have no areas initially
	areas, err := registrySet.LocationRegistry.GetAreas(ctx, location.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(areas, qt.HasLen, 0)
}

// TestLocationRegistry_SearchByName runs the name search against PostgreSQL.
// The match is a case-insensitive substring, the rows come back ordered by
// name, and RLS keeps another group's matching location out. Each returned
// location must equal the stored row field by field, so a column scanned into
// the wrong field fails the test.
func TestLocationRegistry_SearchByName(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	user := getTestUser(c, registrySet)
	ctx := appctx.WithUser(c.Context(), user)

	seeds := []models.Location{
		{Name: "Summer House", Address: "7 Lake Road", Icon: "tree", Description: "by the water"},
		{Name: "City apartment", Address: "21 Elm Street", Icon: "building", Description: "fourth floor"},
		{Name: "Office", Address: "1 Market Square", Icon: "briefcase", Description: "desk by the window"},
	}
	stored := make(map[string]*models.Location, len(seeds))
	for _, seed := range seeds {
		created, err := registrySet.LocationRegistry.Create(ctx, seed)
		c.Assert(err, qt.IsNil)
		got, err := registrySet.LocationRegistry.Get(ctx, created.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(got.Name, qt.Equals, seed.Name)
		c.Assert(got.Address, qt.Equals, seed.Address)
		c.Assert(got.Icon, qt.Equals, seed.Icon)
		c.Assert(got.Description, qt.Equals, seed.Description)
		c.Assert(got.TenantID, qt.Equals, user.TenantID)
		c.Assert(got.CreatedByUserID, qt.Equals, user.ID)
		stored[seed.Name] = got
	}

	setB, _ := newSecondGroupSet(t, user)
	_, err := setB.LocationRegistry.Create(ctx, models.Location{Name: "House of group B", Address: "9 Hill Road"})
	c.Assert(err, qt.IsNil)

	// SearchByName is on the PostgreSQL type, not on registry.LocationRegistry.
	search, ok := registrySet.LocationRegistry.(*postgres.LocationRegistry)
	c.Assert(ok, qt.IsTrue)

	testCases := []struct {
		name  string
		query string
		want  []string
	}{
		{name: "case-insensitive substring, ordered by name", query: "HOUSE", want: []string{"Summer House"}},
		{name: "substring in the middle of the name", query: "Y APART", want: []string{"City apartment"}},
		{name: "several matches, ordered by name", query: "e", want: []string{"City apartment", "Office", "Summer House"}},
		{name: "no match", query: "garage"},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			want := make([]*models.Location, 0, len(tc.want))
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
