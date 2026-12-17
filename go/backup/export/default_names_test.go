package export_test

import (
	"context"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/backup/export"
	"go.5x5.cz/inventario/internal/backupsign"
	_ "go.5x5.cz/inventario/internal/fileblob"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
)

// newNamedGroupFixture seeds a tenant, a user and a group called groupName,
// and returns a context carrying the user and the group, as a group-scoped
// request does.
func newNamedGroupFixture(c *qt.C, groupName string) (*registry.FactorySet, context.Context) {
	c.Helper()
	factorySet := memory.NewFactorySet()
	user := must.Must(factorySet.UserRegistry.Create(context.Background(), models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: "test-tenant"},
		Email:               "names@example.com",
		Name:                "Names Test",
		IsActive:            true,
	}))
	must.Must(factorySet.TenantRegistry.Create(context.Background(), models.Tenant{
		EntityID: models.EntityID{ID: "test-tenant"},
		Name:     "Test Tenant",
	}))
	group := must.Must(factorySet.LocationGroupRegistry.Create(context.Background(), models.LocationGroup{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: "test-tenant"},
		Slug:                must.Must(models.GenerateGroupSlug()),
		Name:                groupName,
		Status:              models.LocationGroupStatusActive,
		CreatedBy:           user.ID,
	}))
	ctx := appctx.WithGroup(appctx.WithUser(context.Background(), user), group)
	return factorySet, ctx
}

func TestCreateExportFromUserInput_DefaultDescriptionNamesGroupAndScope(t *testing.T) {
	cases := []struct {
		name       string
		input      models.Export
		wantPrefix string
	}{
		{
			name:       "full group backup",
			input:      models.Export{Type: models.ExportTypeFullDatabase},
			wantPrefix: "Backup · Family Home · Full group backup · ",
		},
		{
			name: "selected items",
			input: models.Export{
				Type: models.ExportTypeSelectedItems,
				SelectedItems: []models.ExportSelectedItem{
					{ID: "missing-item", Type: models.ExportSelectedItemTypeCommodity},
				},
			},
			wantPrefix: "Backup · Family Home · Selected items · ",
		},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			factorySet, ctx := newNamedGroupFixture(c, "Family Home")
			registrySet := must.Must(factorySet.CreateUserRegistrySet(ctx))

			created, err := export.CreateExportFromUserInput(ctx, registrySet, new(tc.input))
			c.Assert(err, qt.IsNil)

			c.Assert(strings.HasPrefix(created.Description, tc.wantPrefix), qt.IsTrue,
				qt.Commentf("description: %q", created.Description))
			c.Assert(strings.HasSuffix(created.Description, " UTC"), qt.IsTrue,
				qt.Commentf("description: %q", created.Description))
		})
	}
}

func TestCreateExportFromUserInput_KeepsUserDescription(t *testing.T) {
	c := qt.New(t)
	factorySet, ctx := newNamedGroupFixture(c, "Family Home")
	registrySet := must.Must(factorySet.CreateUserRegistrySet(ctx))

	created, err := export.CreateExportFromUserInput(ctx, registrySet, &models.Export{
		Type:        models.ExportTypeFullDatabase,
		Description: "Before the move",
	})
	c.Assert(err, qt.IsNil)
	c.Assert(created.Description, qt.Equals, "Before the move")
}

// TestProcessExport_DownloadNameNamesGroupAndScope checks the name the
// browser saves a finished backup under: the group, the scope and the
// creation time, so two groups' backups in one folder read apart.
func TestProcessExport_DownloadNameNamesGroupAndScope(t *testing.T) {
	c := qt.New(t)
	factorySet, ctx := newNamedGroupFixture(c, "Family Home")
	registrySet := must.Must(factorySet.CreateUserRegistrySet(ctx))

	created, err := export.CreateExportFromUserInput(ctx, registrySet, &models.Export{
		Type:            models.ExportTypeFullDatabase,
		IncludeFileData: true,
	})
	c.Assert(err, qt.IsNil)

	seed := make([]byte, backupsign.SeedSize)
	signer := must.Must(backupsign.NewSigner(seed))
	uploadLocation := "file:///" + c.TempDir() + "?create_dir=1"
	service := export.NewExportService(factorySet, uploadLocation, signer)
	c.Assert(service.ProcessExport(ctx, created.ID), qt.IsNil)

	finished, err := registrySet.ExportRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(finished.Status, qt.Equals, models.ExportStatusCompleted)
	c.Assert(finished.FileID, qt.IsNotNil)

	file, err := registrySet.FileRegistry.Get(ctx, *finished.FileID)
	c.Assert(err, qt.IsNil)
	c.Assert(file.File, qt.IsNotNil)
	wantDate := created.CreatedDate.ToTime().UTC().Format("2006-01-02-1504")
	c.Assert(file.Path, qt.Equals, "inventario-family-home-full-group-backup-"+wantDate)
	// The blob key keeps its own form; only the download name changed.
	c.Assert(file.OriginalPath, qt.Equals, finished.FilePath)
}
