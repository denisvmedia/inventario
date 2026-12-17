package postgres_test

import (
	"context"
	"fmt"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
)

// ListByRestoreOperations returns the steps of the listed operations only,
// grouped by operation, and nothing for an empty list.
func TestRestoreStepRegistry_ListByRestoreOperations(t *testing.T) {
	c := qt.New(t)

	set, _ := setupTestRegistrySet(t)
	user := getTestUser(c, set)
	ctx := appctx.WithUser(context.Background(), user)

	export, err := set.ExportRegistry.Create(ctx, models.Export{
		Type:        models.ExportTypeFullDatabase,
		Status:      models.ExportStatusCompleted,
		Description: "Export for ListByRestoreOperations",
		CreatedDate: models.PNow(),
	})
	c.Assert(err, qt.IsNil)

	// Three operations with one, two and three steps.
	stepNames := map[string][]string{}
	var operationIDs []string
	for i := range 3 {
		op, err := set.RestoreOperationRegistry.Create(ctx, models.RestoreOperation{
			ExportID:    export.ID,
			Description: "Restore for ListByRestoreOperations",
			Status:      models.RestoreStatusCompleted,
			Options:     models.RestoreOptions{Strategy: "full_replace"},
			CreatedDate: models.PNow(),
		})
		c.Assert(err, qt.IsNil)
		operationIDs = append(operationIDs, op.ID)

		for j := range i + 1 {
			name := fmt.Sprintf("operation %d step %d", i, j)
			_, err := set.RestoreStepRegistry.Create(ctx, models.RestoreStep{
				RestoreOperationID: op.ID,
				Name:               name,
				Result:             models.RestoreStepResultSuccess,
				CreatedDate:        models.PNow(),
				UpdatedDate:        models.PNow(),
			})
			c.Assert(err, qt.IsNil)
			stepNames[op.ID] = append(stepNames[op.ID], name)
		}
	}

	for _, tc := range []struct {
		name string
		ids  []string
		want map[string][]string
	}{
		{
			name: "an empty list returns no steps",
			ids:  []string{},
			want: map[string][]string{},
		},
		{
			name: "the steps of an operation not listed are left out",
			ids:  []string{operationIDs[0], operationIDs[2]},
			want: map[string][]string{
				operationIDs[0]: stepNames[operationIDs[0]],
				operationIDs[2]: stepNames[operationIDs[2]],
			},
		},
		{
			name: "an unknown id matches nothing",
			ids:  []string{operationIDs[1], "no-such-operation"},
			want: map[string][]string{
				operationIDs[1]: stepNames[operationIDs[1]],
			},
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)

			got, err := set.RestoreStepRegistry.ListByRestoreOperations(ctx, tc.ids)
			c.Assert(err, qt.IsNil)

			gotNames := map[string][]string{}
			for opID, steps := range got {
				for _, step := range steps {
					gotNames[opID] = append(gotNames[opID], step.Name)
				}
			}
			c.Check(gotNames, qt.ContentEquals, tc.want)
		})
	}
}
