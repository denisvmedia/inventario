package memory_test

import (
	"context"
	"fmt"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/registry/registrytest"
)

func TestThumbnailSlotContract_Memory(t *testing.T) {
	registrytest.RunThumbnailSlotContract(t, newMemoryThumbnailSlotEnv)
}

func newMemoryThumbnailSlotEnv(*testing.T) registrytest.ThumbnailSlotEnv {
	ctx := context.Background()
	fs := memory.NewFactorySet()
	jobs := fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	files := 0

	return registrytest.ThumbnailSlotEnv{
		Ctx:   ctx,
		Jobs:  jobs,
		Slots: fs.UserConcurrencySlotRegistryFactory.CreateServiceRegistry(),
		Users: [2]string{"user-1", "user-2"},
		NewJob: func(c *qt.C, userID string) *models.ThumbnailGenerationJob {
			c.Helper()
			files++
			job, err := jobs.Create(ctx, models.ThumbnailGenerationJob{
				TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: "tenant-1", UserID: userID},
				FileID:                  fmt.Sprintf("file-%d", files),
				Status:                  models.ThumbnailStatusPending,
				MaxAttempts:             3,
			})
			c.Assert(err, qt.IsNil)
			return job
		},
	}
}
