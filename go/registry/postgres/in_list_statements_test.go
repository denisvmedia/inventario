package postgres_test

import (
	"fmt"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// A filter on a list of values sends the list as one array argument, so a
// registry call runs the same statements whatever the number of values. The
// pool keeps every statement prepared (postgres.ParsePoolConfig); an IN with a
// placeholder per value would prepare another statement for every length and
// fill the connection's statement cache with variants of one query (#3154).
// These tests run a call with lists of several lengths on the one connection
// of newColumnChangeFixture and compare what that connection keeps prepared.

// preparedStatements returns the text of every statement the fixture's
// connection keeps prepared.
func (fx columnChangeFixture) preparedStatements(c *qt.C) []string {
	c.Helper()
	rows, err := fx.pool.Query(fx.ctx, "SELECT statement FROM pg_prepared_statements ORDER BY statement")
	c.Assert(err, qt.IsNil)
	statements, err := pgx.CollectRows(rows, pgx.RowTo[string])
	c.Assert(err, qt.IsNil)
	return statements
}

// assertListLengthsShareStatements runs call with a list of one value, then
// with longer lists, and checks that the longer lists prepare nothing new.
// filter is the array form of the predicate, which a prepared statement must
// hold: without it the check could pass on a call that never reached the
// filter.
func (fx columnChangeFixture) assertListLengthsShareStatements(c *qt.C, filter string, call func(n int)) {
	c.Helper()
	call(1)
	prepared := fx.preparedStatements(c)
	for _, n := range []int{2, 5} {
		call(n)
		c.Assert(fx.preparedStatements(c), qt.DeepEquals, prepared,
			qt.Commentf("a list of %d values prepared another statement", n))
	}

	withFilter := 0
	for _, statement := range prepared {
		if strings.Contains(statement, filter) {
			withFilter++
		}
	}
	c.Assert(withFilter, qt.Not(qt.Equals), 0, qt.Commentf("no prepared statement holds %q", filter))
}

// The item list filters by status, type and seller through go-sqlbuilder.
func TestCommodityRegistry_ListPaginated_StatusCountsShareStatements(t *testing.T) {
	c := qt.New(t)
	fx := newColumnChangeFixture(t)
	statuses := []models.CommodityStatus{
		models.CommodityStatusInUse,
		models.CommodityStatusSold,
		models.CommodityStatusLost,
		models.CommodityStatusDisposed,
		models.CommodityStatusWrittenOff,
	}

	fx.assertListLengthsShareStatements(c, "status = ANY(", func(n int) {
		_, _, err := fx.set.CommodityRegistry.ListPaginated(fx.ctx, 0, 10, registry.CommodityListOptions{Statuses: statuses[:n]})
		c.Assert(err, qt.IsNil)
	})
}

// The item search matches the select options whose label holds the term as
// (field, option) pairs, one pair per matching option.
func TestCommodityRegistry_ListPaginated_SearchOptionCountsShareStatements(t *testing.T) {
	c := qt.New(t)
	fx := newColumnChangeFixture(t)

	fx.assertListLengthsShareStatements(c, "unnest(", func(n int) {
		refs := make([]registry.CustomFieldOptionRef, n)
		for i := range refs {
			refs[i] = registry.CustomFieldOptionRef{FieldID: fmt.Sprintf("field-%d", i), OptionID: fmt.Sprintf("option-%d", i)}
		}
		_, _, err := fx.set.CommodityRegistry.ListPaginated(fx.ctx, 0, 10, registry.CommodityListOptions{
			Search:             "qq",
			SearchCustomFields: registry.CustomFieldSearch{Options: map[string][]registry.CustomFieldOptionRef{"qq": refs}},
		})
		c.Assert(err, qt.IsNil)
	})
}

// The restore steps of several operations are read through the store's
// ScanByFieldIn.
func TestRestoreStepRegistry_ListByRestoreOperations_IDCountsShareStatements(t *testing.T) {
	c := qt.New(t)
	fx := newColumnChangeFixture(t)

	fx.assertListLengthsShareStatements(c, "restore_operation_id = ANY(", func(n int) {
		ids := make([]string, n)
		for i := range ids {
			ids[i] = fmt.Sprintf("restore-operation-%d", i)
		}
		_, err := fx.set.RestoreStepRegistry.ListByRestoreOperations(fx.ctx, ids)
		c.Assert(err, qt.IsNil)
	})
}
