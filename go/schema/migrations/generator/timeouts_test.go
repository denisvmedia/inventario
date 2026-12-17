package generator_test

import (
	"os"
	"path/filepath"
	"testing"

	qt "github.com/frankban/quicktest"
	"ptah.run/migration/migrationfile"

	"go.5x5.cz/inventario/schema/migrations/generator"
)

const generatedHeader = "-- Migration generated from schema differences\n" +
	"-- Generated on: 2026-12-17T12:00:00Z\n" +
	"-- Direction: UP\n"

func TestEnsureTimeoutDirectives_AddsBothAfterHeader(t *testing.T) {
	c := qt.New(t)

	sql := generatedHeader + "\nCREATE INDEX \"widgets_name_idx\" ON \"widgets\" (\"name\");"
	got, changed, err := generator.EnsureTimeoutDirectives(sql)
	c.Assert(err, qt.IsNil)
	c.Assert(changed, qt.IsTrue)
	c.Assert(got, qt.Equals, generatedHeader+
		"-- +ptah lock_timeout=3s\n"+
		"-- +ptah statement_timeout=30s\n"+
		"\nCREATE INDEX \"widgets_name_idx\" ON \"widgets\" (\"name\");")
}

func TestEnsureTimeoutDirectives_AddsTheMissingOne(t *testing.T) {
	c := qt.New(t)

	sql := generatedHeader + "-- +ptah lock_timeout=5s\n\nDROP INDEX \"widgets_name_idx\";\n"
	got, changed, err := generator.EnsureTimeoutDirectives(sql)
	c.Assert(err, qt.IsNil)
	c.Assert(changed, qt.IsTrue)
	c.Assert(got, qt.Equals, generatedHeader+
		"-- +ptah lock_timeout=5s\n"+
		"-- +ptah statement_timeout=30s\n"+
		"\nDROP INDEX \"widgets_name_idx\";\n")
}

func TestEnsureTimeoutDirectives_AddsHeaderToBareFile(t *testing.T) {
	c := qt.New(t)

	got, changed, err := generator.EnsureTimeoutDirectives("COMMENT ON TABLE \"widgets\" IS 'Things';\n")
	c.Assert(err, qt.IsNil)
	c.Assert(changed, qt.IsTrue)
	c.Assert(got, qt.Equals, "-- +ptah lock_timeout=3s\n"+
		"-- +ptah statement_timeout=30s\n"+
		"\nCOMMENT ON TABLE \"widgets\" IS 'Things';\n")
}

func TestEnsureTimeoutDirectives_KeepsStatedTimeouts(t *testing.T) {
	c := qt.New(t)

	sql := generatedHeader + "-- +ptah lock_timeout=3s\n-- +ptah statement_timeout=30s\n\nALTER TABLE \"widgets\" ADD COLUMN \"note\" TEXT;\n"
	got, changed, err := generator.EnsureTimeoutDirectives(sql)
	c.Assert(err, qt.IsNil)
	c.Assert(changed, qt.IsFalse)
	c.Assert(got, qt.Equals, sql)
}

func TestEnsureTimeoutDirectives_LeavesNoTransactionFile(t *testing.T) {
	c := qt.New(t)

	sql := generatedHeader + "-- +ptah no_transaction\n\nCREATE INDEX CONCURRENTLY \"widgets_note_idx\" ON \"widgets\" (\"note\");\n"
	got, changed, err := generator.EnsureTimeoutDirectives(sql)
	c.Assert(err, qt.IsNil)
	c.Assert(changed, qt.IsFalse)
	c.Assert(got, qt.Equals, sql)
}

func TestEnsureTimeoutDirectives_LeavesFileWithoutStatements(t *testing.T) {
	c := qt.New(t)

	sql := "-- Migration rollback\n-- +ptah empty_rollback\n"
	got, changed, err := generator.EnsureTimeoutDirectives(sql)
	c.Assert(err, qt.IsNil)
	c.Assert(changed, qt.IsFalse)
	c.Assert(got, qt.Equals, sql)
}

func TestEnsureTimeoutDirectives_InvalidDirective(t *testing.T) {
	c := qt.New(t)

	_, _, err := generator.EnsureTimeoutDirectives(generatedHeader + "-- +ptah lock_timeout=soon\n\nDROP INDEX \"x\";\n")
	c.Assert(err, qt.ErrorMatches, `failed to read the timeout directives: invalid \+ptah lock_timeout value.*`)
}

// The migrations Ptah wrote without the directives, because none of their
// statements is on its list of table-lock waiters: a COMMENT ON, a CREATE
// UNIQUE INDEX on a table every request reads, and a DROP INDEX.
func TestEnsureTimeoutDirectives_CoversMigrationsPtahLeftBare(t *testing.T) {
	for _, name := range []string{
		"1795640262_add_policy_and_function_comments.up.sql",
		"1795785551_make_tenant_domain_unique.up.sql",
		"1795799350_drop_custom_field_text_btree.up.sql",
	} {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)

			content, err := os.ReadFile("../_sqldata/" + name)
			c.Assert(err, qt.IsNil)
			before, err := migrationfile.ParseTimeoutsForDialect(string(content), "postgres")
			c.Assert(err, qt.IsNil)
			c.Assert(before.IsZero(), qt.IsTrue)

			got, changed, err := generator.EnsureTimeoutDirectives(string(content))
			c.Assert(err, qt.IsNil)
			c.Assert(changed, qt.IsTrue)
			after, err := migrationfile.ParseTimeoutsForDialect(got, "postgres")
			c.Assert(err, qt.IsNil)
			c.Assert(after.LockTimeout.String(), qt.Equals, "3s")
			c.Assert(after.StatementTimeout.String(), qt.Equals, "30s")
		})
	}
}

func TestAddTimeoutDirectives_RewritesTheFilesThatNeedIt(t *testing.T) {
	c := qt.New(t)

	dir := t.TempDir()
	up := filepath.Join(dir, "1700000000_add_index.up.sql")
	down := filepath.Join(dir, "1700000000_add_index.down.sql")
	concurrent := filepath.Join(dir, "1700000001_add_index_concurrently.up.sql")
	stated := generatedHeader + "-- +ptah lock_timeout=3s\n-- +ptah statement_timeout=30s\n\nDROP INDEX \"widgets_name_idx\";\n"
	outside := generatedHeader + "-- +ptah no_transaction\n\nCREATE INDEX CONCURRENTLY \"widgets_note_idx\" ON \"widgets\" (\"note\");\n"
	c.Assert(os.WriteFile(up, []byte(generatedHeader+"\nCREATE INDEX \"widgets_name_idx\" ON \"widgets\" (\"name\");\n"), 0o600), qt.IsNil)
	c.Assert(os.WriteFile(down, []byte(stated), 0o600), qt.IsNil)
	c.Assert(os.WriteFile(concurrent, []byte(outside), 0o600), qt.IsNil)

	changed, err := generator.AddTimeoutDirectives(dir, up, down, concurrent)
	c.Assert(err, qt.IsNil)
	c.Assert(changed, qt.DeepEquals, []string{"1700000000_add_index.up.sql"})

	content, err := os.ReadFile(up)
	c.Assert(err, qt.IsNil)
	c.Assert(string(content), qt.Equals, generatedHeader+
		"-- +ptah lock_timeout=3s\n"+
		"-- +ptah statement_timeout=30s\n"+
		"\nCREATE INDEX \"widgets_name_idx\" ON \"widgets\" (\"name\");\n")
	info, err := os.Stat(up)
	c.Assert(err, qt.IsNil)
	c.Assert(info.Mode().Perm(), qt.Equals, os.FileMode(0o600))

	content, err = os.ReadFile(down)
	c.Assert(err, qt.IsNil)
	c.Assert(string(content), qt.Equals, stated)
	content, err = os.ReadFile(concurrent)
	c.Assert(err, qt.IsNil)
	c.Assert(string(content), qt.Equals, outside)
}

func TestAddTimeoutDirectives_MissingFile(t *testing.T) {
	c := qt.New(t)

	_, err := generator.AddTimeoutDirectives(t.TempDir(), "1700000000_gone.up.sql")
	c.Assert(err, qt.ErrorMatches, `failed to stat the generated migration.*`)
}
