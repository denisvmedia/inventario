package postgres

import (
	"strings"

	sqlb "github.com/huandu/go-sqlbuilder"
)

// Dynamic WHERE and ORDER BY in this package go through go-sqlbuilder: it
// numbers the placeholders, and one WhereClause can serve both the count and
// the data query of a paginated list so the total always describes the page.
//
// Values reach the database only as arguments. Column names, table names and
// sort directions are written into the SQL text, so they must come from code:
// a constant, a TableNames method or a switch over a validated enum, never a
// request parameter.

// newSelect starts a PostgreSQL SELECT, so the `$N` flavor is chosen in one
// place rather than at each call site.
func newSelect() *sqlb.SelectBuilder {
	return sqlb.PostgreSQL.NewSelectBuilder()
}

// andWhere joins the non-empty exprs with AND into one WHERE clause, whose
// arguments are held by cond. It returns nil when no expr is left, see
// addWhere.
func andWhere(cond *sqlb.Cond, exprs ...string) *sqlb.WhereClause {
	wc := sqlb.NewWhereClause()
	empty := true
	for _, expr := range exprs {
		if expr == "" {
			continue
		}
		wc.AddWhereExpr(cond.Args, expr)
		empty = false
	}
	if empty {
		return nil
	}
	return wc
}

// addWhere attaches wc to sb. A nil wc leaves sb without a WHERE: attaching an
// empty clause would leave a stray space where WHERE would have been.
func addWhere(sb *sqlb.SelectBuilder, wc *sqlb.WhereClause) *sqlb.SelectBuilder {
	if wc != nil {
		sb.AddWhereClause(wc)
	}
	return sb
}

// paginate sets LIMIT and OFFSET with negative values clamped to zero.
// go-sqlbuilder drops a negative LIMIT altogether, which would turn a bad
// limit into every row of the table.
func paginate(sb *sqlb.SelectBuilder, offset, limit int) *sqlb.SelectBuilder {
	return sb.Limit(max(limit, 0)).Offset(max(offset, 0))
}

// likeEscaper escapes the LIKE wildcards and the escape character itself.
// Backslash is PostgreSQL's default LIKE escape, so no ESCAPE clause is
// needed.
var likeEscaper = strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`)

// containsPattern turns text into a LIKE/ILIKE pattern that matches it as a
// literal substring: a % or _ the user typed matches only itself, as it does
// in the memory backend's strings.Contains.
func containsPattern(text string) string {
	return "%" + likeEscaper.Replace(text) + "%"
}

// A list of values reaches the database as one array argument, never as an
// IN with a placeholder per value. The pool keeps every statement it runs
// prepared (ParsePoolConfig), and each list length of an IN is another
// statement text: another entry in the connection's statement cache and
// another prepared statement on the server. `column = ANY($n)` is one
// statement for every length. PostgreSQL rewrites an IN list to the same
// `= ANY` form, so a custom plan, made for the values of one run, uses the
// same index. A generic plan does not see the array and estimates ten
// values.

// anyOf is "column IN values" as `column = ANY($n)`. Like IN, it is false for
// an empty list and never true for a NULL column.
func anyOf[T ~string](cond *sqlb.Cond, column string, values []T) string {
	return column + " = ANY(" + cond.Var(textArray(values)) + ")"
}

// noneOf is "column NOT IN values" as `column <> ALL($n)`. Like NOT IN, it is
// never true for a NULL column when the list has values. For an empty list,
// which NOT IN cannot spell, it is true for every row, NULL columns included.
func noneOf[T ~string](cond *sqlb.Cond, column string, values []T) string {
	return column + " <> ALL(" + cond.Var(textArray(values)) + ")"
}

// textArray copies string-kinded values into a []string, which pgx sends as
// a text array. The result is never nil: pgx sends a nil slice as NULL, and
// `<> ALL(NULL)` matches nothing where an empty list should match everything.
func textArray[T ~string](in []T) []string {
	out := make([]string, len(in))
	for i, v := range in {
		out[i] = string(v)
	}
	return out
}
