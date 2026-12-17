package store_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/postgres/store"
)

// Insert assigns no id, and the id is the primary key: rows inserted without
// one would all share the empty id, and the table could hold only one of them
// (#3143). Insert refuses such an entity before it reaches the database, so
// the test needs no transaction.
func TestTxExecutor_InsertRefusesAnEntityWithoutAnID(t *testing.T) {
	c := qt.New(t)

	err := store.NewTxRegistry[models.UserConcurrencySlot](nil, "user_concurrency_slots").Insert(context.Background(), &models.UserConcurrencySlot{
		JobID:  "job-1",
		Status: models.SlotStatusActive,
	})
	c.Assert(err, qt.ErrorIs, store.ErrIDRequired)
}
