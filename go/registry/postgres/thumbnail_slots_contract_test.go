package postgres_test

import (
	"context"
	"fmt"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/registrytest"
)

func TestThumbnailSlotContract_Postgres(t *testing.T) {
	registrytest.RunThumbnailSlotContract(t, newPostgresThumbnailSlotEnv)
}

func newPostgresThumbnailSlotEnv(t *testing.T) registrytest.ThumbnailSlotEnv {
	c := qt.New(t)
	ctx := context.Background()
	fx := newFileLinkPGFixture(t)
	other := createPGTenantUser(c, fx.factorySet, fx.user.TenantID, "thumbnail-slots@example.com")
	jobs := fx.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	files := 0

	return registrytest.ThumbnailSlotEnv{
		Ctx:   ctx,
		Jobs:  jobs,
		Slots: fx.factorySet.UserConcurrencySlotRegistryFactory.CreateServiceRegistry(),
		Users: [2]string{fx.user.ID, other.ID},
		NewJob: func(c *qt.C, userID string) *models.ThumbnailGenerationJob {
			c.Helper()
			files++
			job, err := jobs.Create(ctx, models.ThumbnailGenerationJob{
				TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: fx.user.TenantID, UserID: userID},
				FileID:                  fx.file(c, fmt.Sprintf("thumbnail-slot-%d", files), 1).ID,
				Status:                  models.ThumbnailStatusPending,
				MaxAttempts:             3,
			})
			c.Assert(err, qt.IsNil)
			return job
		},
	}
}
