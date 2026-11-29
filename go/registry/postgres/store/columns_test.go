package store_test

import (
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/postgres/store"
)

type columnsRow struct {
	models.TenantGroupAwareEntityID
	Name  string   `db:"name"`
	Links []string `db:"-"`
}

func TestColumns(t *testing.T) {
	c := qt.New(t)
	c.Assert(store.Columns[columnsRow](), qt.Equals, "id, uuid, tenant_id, group_id, created_by_user_id, name")
}

func TestAliasedColumns(t *testing.T) {
	c := qt.New(t)
	c.Assert(store.AliasedColumns[columnsRow]("r"), qt.Equals,
		"r.id, r.uuid, r.tenant_id, r.group_id, r.created_by_user_id, r.name")
}

// A file's metadata is an embedded pointer, which the scanner allocates, so
// its columns are part of the list whether or not a value carries it.
func TestColumns_EmbeddedPointer(t *testing.T) {
	c := qt.New(t)
	columns := strings.Split(store.Columns[models.FileEntity](), ", ")
	c.Assert(columns, qt.Contains, "original_path")
	c.Assert(columns, qt.Contains, "mime_type")
	c.Assert(columns, qt.Not(qt.Contains), "-")
}

// A generated column is read back, so it is in the list, although no INSERT or
// UPDATE names it.
func TestColumns_GeneratedColumn(t *testing.T) {
	c := qt.New(t)
	columns := strings.Split(store.Columns[models.Commodity](), ", ")
	c.Assert(columns, qt.Contains, "search_text")
}
