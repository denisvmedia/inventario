package postgres_test

import (
	"testing"

	"go.5x5.cz/inventario/registry/registrytest"
)

func TestCommoditySearchContract_Postgres(t *testing.T) {
	registrytest.RunCommoditySearchContract(t, newPostgresSearchEnv)
}

func TestCommodityCountsContract_Postgres(t *testing.T) {
	registrytest.RunCommodityCountsContract(t, newPostgresSearchEnv)
}

func TestCommodityWarrantyDatesContract_Postgres(t *testing.T) {
	registrytest.RunCommodityWarrantyDatesContract(t, newPostgresSearchEnv)
}

// newPostgresSearchEnv returns the first group of a fresh fixture, which
// holds one area and no items.
func newPostgresSearchEnv(t *testing.T) registrytest.CommoditySearchEnv {
	fx := newTagPGFixture(t)
	return registrytest.CommoditySearchEnv{
		Ctx:         fx.ctxA,
		Commodities: fx.groupASet.CommodityRegistry,
		Tags:        fx.groupASet.TagRegistry,
		AreaID:      fx.areaAID,
	}
}
