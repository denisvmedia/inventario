package postgres_test

import (
	"context"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"path/filepath"
	"runtime"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/multitracer"
	"github.com/jackc/pgx/v5/pgxpool"

	"go.5x5.cz/inventario/internal/sqlwildcard"
	"go.5x5.cz/inventario/registry/postgres"
)

// The registries name the columns they read: a statement with a wildcard
// select list returns whatever columns its table has, so a migration that adds
// or drops a column changes its result, and a connection that prepared it
// before the migration fails its next execution (#3112, #3136). Two guards
// keep wildcards out. TestRegistrySource_NamesSelectedColumns reads the
// source. selectListGuard watches the statements the suite runs on pgx pools
// that carry it (the shared pool, and every pool a test builds through
// guardPool), which covers SQL built at run time, for the code paths those
// tests reach. thumbnail_generation_jobs_test.go reaches the registry through
// lib/pq, which the guard cannot watch.

// registrySQLDirs are the directories whose code runs SQL on the registry's
// connections: the registry itself, the registry's internal packages, and the
// currency conversion the currency-migration worker runs inside the
// registry's transaction.
var registrySQLDirs = []string{
	".",
	filepath.Join("..", "internal"),
	filepath.Join("..", "..", "internal", "currency"),
}

// TestRegistrySource_NamesSelectedColumns fails on a wildcard select list in a
// string literal of the registry's source, and on a call that prepares a
// statement, whose result columns would be fixed for the life of the
// connection. It also fails on an In or NotIn call (go-sqlbuilder, sqlx),
// which writes one placeholder per value: each list length would be another
// statement in the connection's cache (#3154).
func TestRegistrySource_NamesSelectedColumns(t *testing.T) {
	for _, dir := range registrySQLDirs {
		t.Run(dir, func(t *testing.T) {
			c := qt.New(t)

			findings, scanned, err := scanRegistrySource(dir)
			c.Assert(err, qt.IsNil)
			// The walk must reach the code at all, or an empty result
			// proves nothing.
			c.Assert(scanned > 0, qt.IsTrue, qt.Commentf("no source file scanned"))
			c.Assert(findings, qt.HasLen, 0, qt.Commentf("\n%s", strings.Join(findings, "\n")))
		})
	}
}

// The scan reports each kind of wildcard, a prepare call and an IN list in a
// file written to break the rules.
func TestRegistrySource_NamesSelectedColumns_ReportsAWildcard(t *testing.T) {
	c := qt.New(t)

	findings, scanned, err := scanRegistrySource(filepath.Join("testdata", "select_list_guard"))
	c.Assert(err, qt.IsNil)
	c.Assert(scanned, qt.Equals, 1)
	c.Assert(findings, qt.DeepEquals, []string{
		"testdata/select_list_guard/wildcards.go:11: SELECT *",
		"testdata/select_list_guard/wildcards.go:14: RETURNING *",
		"testdata/select_list_guard/wildcards.go:16: f.*",
		"testdata/select_list_guard/wildcards.go:17: *",
		"testdata/select_list_guard/wildcards.go:20: PrepareContext call",
		"testdata/select_list_guard/wildcards.go:22: In call (pass the list as one array argument)",
		"testdata/select_list_guard/wildcards.go:23: NotIn call (pass the list as one array argument)",
		"testdata/select_list_guard/wildcards.go:24: In call (pass the list as one array argument)",
	})
}

// The guard reports a statement with a wildcard select list that runs through
// pgx, and lets count(*) and EXISTS (SELECT 1 ...) through. It runs on its own
// pool, so the reports reach the recorder instead of failing this test.
func TestSelectListGuard_ReportsAWildcardStatement(t *testing.T) {
	c := qt.New(t)
	dsn := skipIfNoPostgreSQL(t)

	recorder := &recordingReporter{}
	guard := &selectListGuard{watchers: []errorReporter{recorder}}

	config, err := postgres.ParsePoolConfig(dsn)
	c.Assert(err, qt.IsNil)
	config.ConnConfig.Tracer = guard
	config.MaxConns = 1
	pool, err := pgxpool.NewWithConfig(c.Context(), config)
	c.Assert(err, qt.IsNil)
	t.Cleanup(pool.Close)

	_, err = pool.Exec(c.Context(),
		"SELECT count(*), EXISTS (SELECT 1 FROM (VALUES ($1::int)) AS v(one)) FROM (VALUES (1)) AS v(one)", 1)
	c.Assert(err, qt.IsNil)
	c.Assert(recorder.count(), qt.Equals, 0)

	_, err = pool.Exec(c.Context(), "SELECT * FROM (VALUES ($1::int)) AS v(one)", 1)
	c.Assert(err, qt.IsNil)
	c.Assert(recorder.count(), qt.Equals, 1)
	c.Assert(guard.strayReports(), qt.HasLen, 0)
}

// scanRegistrySource parses the non-test Go files under dir, testdata
// directories left out, and returns a finding for each wildcard in a string
// literal, each call of a method or function whose name starts with
// Prepare, and each In or NotIn call, see isInListCall. It also returns how
// many files it parsed.
func scanRegistrySource(dir string) (findings []string, scanned int, err error) {
	fset := token.NewFileSet()

	err = filepath.WalkDir(dir, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			if d.Name() == "testdata" && path != dir {
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return nil
		}

		file, err := parser.ParseFile(fset, path, nil, parser.SkipObjectResolution)
		if err != nil {
			return err
		}
		scanned++
		findings = append(findings, scanFile(fset, file)...)
		return nil
	})

	return findings, scanned, err
}

func scanFile(fset *token.FileSet, file *ast.File) []string {
	var findings []string

	ast.Inspect(file, func(n ast.Node) bool {
		switch n := n.(type) {
		case *ast.BasicLit:
			if n.Kind != token.STRING {
				return true
			}
			text, err := strconv.Unquote(n.Value)
			if err != nil {
				return true
			}
			pos := fset.Position(n.Pos())
			raw := strings.HasPrefix(n.Value, "`")
			for _, w := range sqlwildcard.Find(text) {
				// Only a raw string spans source lines; a \n escape in an
				// interpreted one does not.
				line := pos.Line
				if raw {
					line += strings.Count(text[:w.Offset], "\n")
				}
				findings = append(findings, fmt.Sprintf("%s:%d: %s", filepath.ToSlash(pos.Filename), line, w.Text))
			}
		case *ast.CallExpr:
			sel, ok := n.Fun.(*ast.SelectorExpr)
			if !ok {
				return true
			}
			pos := fset.Position(n.Pos())
			switch {
			case strings.HasPrefix(sel.Sel.Name, "Prepare"):
				findings = append(findings, fmt.Sprintf("%s:%d: %s call", filepath.ToSlash(pos.Filename), pos.Line, sel.Sel.Name))
			case isInListCall(n, sel):
				findings = append(findings, fmt.Sprintf("%s:%d: %s call (pass the list as one array argument)",
					filepath.ToSlash(pos.Filename), pos.Line, sel.Sel.Name))
			}
		}
		return true
	})

	return findings
}

// isInListCall reports a call of In or NotIn with a column or query and at
// least one value: sqlb.Cond.In, sqlb.Cond.NotIn and sqlx.In. The scan has no
// type information, so the argument count is what tells them from
// time.Time.In, which takes a single location.
func isInListCall(call *ast.CallExpr, sel *ast.SelectorExpr) bool {
	name := sel.Sel.Name
	return (name == "In" || name == "NotIn") && len(call.Args) >= 2
}

// errorReporter is the part of testing.TB that selectListGuard reports to.
type errorReporter interface {
	Errorf(format string, args ...any)
}

// selectListGuard is a pgx query tracer that reports every statement with a
// wildcard select list to the test that watches it. The suite's shared pool
// carries one, sharedSelectListGuard, and skipIfNoPostgreSQL makes each test
// that asks for the database watch it. A statement that runs while no test
// watches is kept, and TestMain fails the run on it.
type selectListGuard struct {
	mu       sync.Mutex
	watchers []errorReporter
	stray    []string
}

var sharedSelectListGuard = &selectListGuard{}

var _ pgx.QueryTracer = (*selectListGuard)(nil)

func (g *selectListGuard) TraceQueryStart(ctx context.Context, _ *pgx.Conn, data pgx.TraceQueryStartData) context.Context {
	found := sqlwildcard.Find(data.SQL)
	if len(found) == 0 {
		return ctx
	}

	texts := make([]string, len(found))
	for i, w := range found {
		texts[i] = w.Text
	}
	g.report(fmt.Sprintf("statement with a wildcard select list (%s), issued by %s:\n%s",
		strings.Join(texts, ", "), registryCaller(), data.SQL))
	return ctx
}

func (*selectListGuard) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

func (g *selectListGuard) report(msg string) {
	g.mu.Lock()
	defer g.mu.Unlock()

	if n := len(g.watchers); n > 0 {
		g.watchers[n-1].Errorf("%s", msg)
		return
	}
	g.stray = append(g.stray, msg)
}

// watch sends the guard's reports to t until t ends. A subtest that watches
// takes the reports from its parent while it runs.
func (g *selectListGuard) watch(t testing.TB) {
	g.mu.Lock()
	g.watchers = append(g.watchers, t)
	g.mu.Unlock()

	t.Cleanup(func() {
		g.mu.Lock()
		defer g.mu.Unlock()
		if i := slices.Index(g.watchers, errorReporter(t)); i >= 0 {
			g.watchers = slices.Delete(g.watchers, i, i+1)
		}
	})
}

// guardPool makes sharedSelectListGuard watch the statements of a pool a test
// builds for itself, next to any tracer the config already has.
func guardPool(config *pgxpool.Config) {
	if config.ConnConfig.Tracer == nil {
		config.ConnConfig.Tracer = sharedSelectListGuard
		return
	}
	config.ConnConfig.Tracer = multitracer.New(config.ConnConfig.Tracer, sharedSelectListGuard)
}

// strayReports returns the reports no test was watching for.
func (g *selectListGuard) strayReports() []string {
	g.mu.Lock()
	defer g.mu.Unlock()
	return slices.Clone(g.stray)
}

// registryCaller names the innermost registry function on the stack, the one
// that issued the statement, or "a test" when the statement came from test
// code.
func registryCaller() string {
	pcs := make([]uintptr, 64)
	frames := runtime.CallersFrames(pcs[:runtime.Callers(3, pcs)])
	for {
		frame, more := frames.Next()
		if strings.HasPrefix(frame.Function, "go.5x5.cz/inventario/registry/postgres.") ||
			strings.HasPrefix(frame.Function, "go.5x5.cz/inventario/registry/postgres/store.") {
			if !strings.HasSuffix(frame.File, "_test.go") {
				return fmt.Sprintf("%s (%s:%d)", frame.Function, filepath.Base(frame.File), frame.Line)
			}
		}
		if !more {
			return "a test"
		}
	}
}

// recordingReporter collects what a guard reports, for the test of the guard.
type recordingReporter struct {
	mu      sync.Mutex
	reports []string
}

func (r *recordingReporter) Errorf(format string, args ...any) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.reports = append(r.reports, fmt.Sprintf(format, args...))
}

func (r *recordingReporter) count() int {
	r.mu.Lock()
	defer r.mu.Unlock()
	return len(r.reports)
}
