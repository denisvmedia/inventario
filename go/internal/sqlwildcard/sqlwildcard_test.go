package sqlwildcard_test

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/internal/sqlwildcard"
)

func TestFind_ReportsWildcards(t *testing.T) {
	tests := []struct {
		name string
		sql  string
		want []string
	}{
		{name: "select star", sql: "SELECT * FROM files WHERE id = $1", want: []string{"SELECT *"}},
		{name: "lowercase", sql: "select * from files", want: []string{"SELECT *"}},
		{name: "returning star", sql: "UPDATE tags SET slug = $1 WHERE id = $2 RETURNING *", want: []string{"RETURNING *"}},
		{name: "alias star", sql: "SELECT f.* FROM files f JOIN file_links l ON l.file_id = f.id", want: []string{"f.*"}},
		{name: "quoted alias star", sql: `SELECT "f".* FROM files "f"`, want: []string{`"f".*`}},
		{name: "star before another column", sql: "SELECT *, COUNT(*) OVER() AS total_count FROM areas", want: []string{"SELECT *"}},
		{name: "star after another column", sql: "SELECT id, * FROM areas", want: []string{", *"}},
		{name: "distinct star", sql: "SELECT DISTINCT * FROM tags", want: []string{"DISTINCT *"}},
		{name: "distinct on star", sql: "SELECT DISTINCT ON (l.entity_id, lower(f.title)) * FROM files f", want: []string{"DISTINCT ON (...) *"}},
		{name: "table query", sql: "TABLE files", want: []string{"TABLE"}},
		{name: "table subquery", sql: "SELECT id FROM (table files) AS f", want: []string{"TABLE"}},
		{name: "table after union", sql: "SELECT * FROM a UNION ALL TABLE b", want: []string{"SELECT *", "TABLE"}},
		{name: "subquery star", sql: "SELECT id FROM (SELECT * FROM files) AS f", want: []string{"SELECT *"}},
		{name: "exists with star", sql: "SELECT EXISTS (SELECT * FROM files WHERE id = $1)", want: []string{"SELECT *"}},
		{name: "star across lines", sql: "SELECT\n\t\t*\n\tFROM files", want: []string{"SELECT *"}},
		{name: "star after a comment", sql: "SELECT /* every column */ * FROM files", want: []string{"SELECT *"}},
		{name: "fragment of a builder call", sql: "*", want: []string{"*"}},
		{name: "fragment with an alias", sql: "t.*", want: []string{"t.*"}},
		{name: "format string", sql: "SELECT *, %s FROM %s", want: []string{"SELECT *"}},
		{name: "two wildcards", sql: "SELECT g.*, t.name FROM location_groups g JOIN tenants t ON t.id = g.tenant_id RETURNING *", want: []string{"g.*", "RETURNING *"}},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(texts(sqlwildcard.Find(tt.sql)), qt.DeepEquals, tt.want)
		})
	}
}

func TestFind_AllowsStarsThatAreNotSelectLists(t *testing.T) {
	tests := []struct {
		name string
		sql  string
	}{
		{name: "count star", sql: "SELECT COUNT(*) FROM files"},
		{name: "window count", sql: "SELECT id, COUNT(*) OVER() AS total_count FROM areas"},
		{name: "exists select one", sql: "SELECT EXISTS (SELECT 1 FROM files WHERE id = $1)"},
		{name: "multiplication", sql: "SELECT price * quantity, (a + b) * 2, $1 * 3 FROM t"},
		{name: "string literal", sql: "SELECT id FROM t WHERE pattern = '*' OR note = 'SELECT * FROM x'"},
		{name: "escaped string literal", sql: `SELECT id FROM t WHERE note = E'it\'s * here'`},
		{name: "doubled quote in literal", sql: "SELECT id FROM t WHERE note = 'it''s SELECT *'"},
		{name: "line comment", sql: "SELECT id -- SELECT * would break prepared statements\nFROM t"},
		{name: "block comment", sql: "SELECT id /* RETURNING * */ FROM t"},
		{name: "nested block comment", sql: "SELECT id /* outer /* SELECT * */ still a comment, t.* */ FROM t"},
		{name: "dollar quoted string", sql: "SELECT $body$ SELECT * FROM t $body$, id FROM t"},
		{name: "empty dollar quote", sql: "SELECT $$ RETURNING * $$"},
		{name: "quoted identifier", sql: `SELECT "SELECT *" FROM t`},
		{name: "named columns", sql: "SELECT id, tenant_id, name FROM areas RETURNING id, name"},
		{name: "placeholder before a star", sql: "SELECT id FROM t WHERE size > $1 * 1024"},
		{name: "distinct on with named columns", sql: "SELECT DISTINCT ON (l.entity_id) f.id, f.title FROM files f"},
		{name: "parenthesized product", sql: "SELECT (a + b) * 2, count(*) * (c) FROM t"},
		{name: "table in ddl", sql: "CREATE TABLE t (id int); ALTER TABLE t ADD c int; LOCK TABLE t"},
		{name: "table as a word", sql: "table"},
		{name: "quoted table", sql: `SELECT "table" FROM t`},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(sqlwildcard.Find(tt.sql), qt.HasLen, 0)
		})
	}
}

func TestFind_ReportsTheOffsetOfTheStar(t *testing.T) {
	c := qt.New(t)
	sql := "SELECT id FROM t RETURNING *"
	found := sqlwildcard.Find(sql)
	c.Assert(found, qt.HasLen, 1)
	c.Assert(sql[found[0].Offset:], qt.Equals, "*")
}

func texts(found []sqlwildcard.Wildcard) []string {
	var out []string
	for _, w := range found {
		out = append(out, w.Text)
	}
	return out
}
