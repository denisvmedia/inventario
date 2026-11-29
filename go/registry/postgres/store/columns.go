package store

import (
	"reflect"
	"strings"
	"sync"

	"go.5x5.cz/inventario/internal/typekit"
)

// The registries name the columns they read instead of selecting `*`. With a
// wildcard, the shape of a result follows the table: a migration that adds or
// drops a column changes what a statement returns, and a statement a
// connection prepared before the migration fails on its next execution. A
// named list keeps the result the same across a column the binary does not
// know.
//
// Columns and AliasedColumns render the list from the struct the rows are
// scanned into, so a field added to a model is read back without anyone
// editing the queries.

// columnCache holds the column names of each struct type, as typekit.DBColumns
// returns them.
var columnCache sync.Map // map[reflect.Type][]string

func columnsOf[T any]() []string {
	t := reflect.TypeFor[T]()
	if cached, ok := columnCache.Load(t); ok {
		if columns, ok := cached.([]string); ok {
			return columns
		}
	}
	columns := typekit.DBColumns(t)
	columnCache.Store(t, columns)
	return columns
}

// Columns returns the select list for scanning rows into T: the column of
// every field of T that has a db tag, embedded structs included, separated by
// commas. Use it for a SELECT or RETURNING list that reads one table.
//
// A query that reads more than the columns of T (a window count, a computed
// value, a column of a joined table) appends those after the list, and the
// struct it scans into has a field for each.
func Columns[T any]() string {
	return strings.Join(columnsOf[T](), ", ")
}

// AliasedColumns is Columns with every column qualified by alias, for a query
// that joins the table of T to others under that alias. The columns keep
// their names in the result, so the rows scan into T as Columns' do.
func AliasedColumns[T any](alias string) string {
	columns := columnsOf[T]()
	qualified := make([]string, len(columns))
	for i, column := range columns {
		qualified[i] = alias + "." + column
	}
	return strings.Join(qualified, ", ")
}
