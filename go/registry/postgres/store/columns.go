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

// columnList is the select list of one struct type, rendered once.
type columnList struct {
	names  []string
	joined string
}

// columnCache holds the columnList of each struct type.
var columnCache sync.Map // map[reflect.Type]columnList

func columnsOf[T any]() columnList {
	t := reflect.TypeFor[T]()
	if cached, ok := columnCache.Load(t); ok {
		if list, ok := cached.(columnList); ok {
			return list
		}
	}
	names := typekit.DBColumns(t)
	list := columnList{names: names, joined: strings.Join(names, ", ")}
	columnCache.Store(t, list)
	return list
}

// Columns returns the select list for scanning rows into T: the column of
// every field of T that has a db tag, embedded structs included, separated by
// commas. Use it for a SELECT or RETURNING list that reads one table.
//
// A query that reads more than the columns of T (a window count, a computed
// value, a column of a joined table) appends those after the list, and the
// struct it scans into has a field for each.
func Columns[T any]() string {
	return columnsOf[T]().joined
}

// AliasedColumns is Columns with every column qualified by alias, for a query
// that joins the table of T to others under that alias. The columns keep
// their names in the result, so the rows scan into T as Columns' do.
func AliasedColumns[T any](alias string) string {
	columns := columnsOf[T]().names
	qualified := make([]string, len(columns))
	for i, column := range columns {
		qualified[i] = alias + "." + column
	}
	return strings.Join(qualified, ", ")
}
