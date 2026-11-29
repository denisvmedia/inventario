package typekit_test

import (
	"reflect"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/internal/typekit"
)

type dbColumnsBase struct {
	ID       string `db:"id"`
	TenantID string `db:"tenant_id"`
}

type dbColumnsDetails struct {
	Path string `db:"path"`
	Size int64  `db:"size"`
}

type dbColumnsEntity struct {
	dbColumnsBase
	Name       string   `db:"name"`
	SearchText string   `db:"search_text" dbwrite:"false"`
	Links      []string `db:"-"`
	Untagged   string
	Meta       map[string]string `db:"meta"`
	Tags       []string          `db:"tags"`
	*dbColumnsDetails
}

type dbColumnsShadowing struct {
	dbColumnsBase
	ID string `db:"id"`
}

func TestDBColumns(t *testing.T) {
	tests := []struct {
		name string
		typ  reflect.Type
		want []string
	}{
		{
			// Embedded structs and embedded pointers contribute their columns
			// in place; db:"-" and untagged fields contribute none; a
			// dbwrite:"false" column is read back, so it is listed; JSONB and
			// array columns are columns like any other.
			name: "entity",
			typ:  reflect.TypeFor[dbColumnsEntity](),
			want: []string{"id", "tenant_id", "name", "search_text", "meta", "tags", "path", "size"},
		},
		{
			name: "pointer to entity",
			typ:  reflect.TypeFor[*dbColumnsEntity](),
			want: []string{"id", "tenant_id", "name", "search_text", "meta", "tags", "path", "size"},
		},
		{
			name: "column mapped twice",
			typ:  reflect.TypeFor[dbColumnsShadowing](),
			want: []string{"id", "tenant_id"},
		},
		{
			name: "not a struct",
			typ:  reflect.TypeFor[string](),
			want: nil,
		},
		{
			name: "nil type",
			typ:  nil,
			want: nil,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(typekit.DBColumns(tt.typ), qt.DeepEquals, tt.want)
		})
	}
}
