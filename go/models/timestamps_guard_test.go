package models_test

import (
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"
	"ptah.run/core/goschema"
	"ptah.run/core/schemamodel"
	"ptah.run/engine/builtin"
)

// The postgres store's insert names every db-tagged column, so a column
// default never fires for a row written through it. A created_at or
// updated_at column that defaults to the current time, or that is NOT NULL
// with no default, gets its value from the model's StampCreated and
// StampUpdated methods (see models.CreateStamper), which the store and the
// memory base registry call; a model without them stores 0001-01-01 (#3120).
var stampedColumns = []string{"created_at", "updated_at"}

// nowDefault matches a column default that is the current time.
var nowDefault = regexp.MustCompile(`(?i)^\s*(now|current_timestamp|localtimestamp|transaction_timestamp|statement_timestamp|clock_timestamp)\s*(\(\s*\d*\s*\))?\s*$`)

// writerSetColumns are the other columns that default to the current time,
// each with what sets it, since the default does not.
var writerSetColumns = map[string]string{
	"audit_logs.timestamp":             "AuditLogRegistry.Create",
	"commodity_events.occurred_at":     "CommodityEventService, LoanReminderService and the currency migration processor",
	"commodity_reminder_sends.sent_at": "CommodityReminderSendRegistry.CreateOnce",
	"exports.created_date":             "ExportRegistry.Create",
	"group_invites_audit.archived_at":  "NewGroupInviteAuditFromInvite",
	"group_memberships.joined_at":      "GroupService and the seed",
	"intake_sources.next_attempt_at":   "IntakeRegistry.CreateSession",
	"maintenance_reminders.sent_at":    "MaintenanceReminderRegistry.CreateOnce",
	"restore_operations.created_date":  "RestoreOperationRegistry.Create",
	"restore_steps.created_date":       "RestoreStepRegistry.Create",
	"restore_steps.updated_date":       "RestoreStepRegistry.Create and Update",
	"storage_quota_reminders.sent_at":  "StorageQuotaReminderRegistry.CreateOnce",
	"system_admin_grants.granted_at":   "SystemAdminGrantRegistry.Grant",
	"user_oauth_identities.linked_at":  "OAuthIdentityRegistry.Create",
	"warranty_reminders.sent_at":       "WarrantyReminderRegistry.CreateOnce",
	"weekly_digest_sends.sent_at":      "WeeklyDigestSendRegistry.ClaimWeek",
}

func TestTimestampDefaultsAreSetInGo(t *testing.T) {
	c := qt.New(t)

	annotations, err := builtin.Annotations()
	c.Assert(err, qt.IsNil)
	db, err := goschema.ParseDir(annotations, ".")
	c.Assert(err, qt.IsNil)
	files := parseModelFiles(c, ".")

	stamped, others := timestampColumns(*db)
	c.Assert(stamped, qt.Not(qt.HasLen), 0)

	c.Check(missingStampers(stamped, files), qt.DeepEquals, []string(nil))
	c.Check(unlistedDefaults(others, writerSetColumns), qt.DeepEquals, []string(nil))
}

// TestTimestampGuardReportsAModelOffThePath runs the checks on models that
// break them, so a change to the checks that makes them pass everything
// fails here.
func TestTimestampGuardReportsAModelOffThePath(t *testing.T) {
	c := qt.New(t)

	const source = `package fixture

import "time"

//ptah:schema:table name="widgets"
type Widget struct {
	//ptah:schema:field name="id" type="TEXT" primary="true"
	ID string
	//ptah:schema:field name="created_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	CreatedAt time.Time
}

//ptah:schema:table name="gadgets"
type Gadget struct {
	//ptah:schema:field name="id" type="TEXT" primary="true"
	ID string
	//ptah:schema:field name="created_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	CreatedAt time.Time
	//ptah:schema:field name="updated_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	UpdatedAt time.Time
	//ptah:schema:field name="seen_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	SeenAt time.Time
	//ptah:schema:field name="checked_at" type="TIMESTAMPTZ" not_null="true" default_expr="NOW()"
	CheckedAt time.Time
}

func (g *Gadget) StampCreated(now time.Time) { g.CreatedAt = now }

func (g Gadget) StampUpdated(now time.Time, stored *Widget) { g.UpdatedAt = now }

//ptah:schema:table name="gizmos"
type Gizmo struct {
	//ptah:schema:field name="id" type="TEXT" primary="true"
	ID string
	//ptah:schema:field name="created_at" type="TIMESTAMP" not_null="true"
	CreatedAt time.Time
	//ptah:schema:field name="updated_at" type="TIMESTAMPTZ" not_null="true" default_expr="now()"
	UpdatedAt time.Time
}

//ptah:schema:table name="gears"
type Gear struct {
	//ptah:schema:field name="id" type="TEXT" primary="true"
	ID string
	//ptah:schema:field name="created_at" type="TIMESTAMP"
	CreatedAt *time.Time
	//ptah:schema:field name="updated_at" type="TIMESTAMP" not_null="true" default_expr="'2020-01-01'"
	UpdatedAt time.Time
}
`
	annotations, err := builtin.Annotations()
	c.Assert(err, qt.IsNil)
	db, err := goschema.ParseSource(annotations, "fixture.go", source)
	c.Assert(err, qt.IsNil)
	file, err := parser.ParseFile(token.NewFileSet(), "fixture.go", source, parser.SkipObjectResolution)
	c.Assert(err, qt.IsNil)

	stamped, others := timestampColumns(db)

	c.Check(missingStampers(stamped, []*ast.File{file}), qt.DeepEquals, []string{
		"gadgets (Gadget): StampCreated does not set UpdatedAt",
		"gadgets (Gadget): StampUpdated must be func (*Gadget) StampUpdated(time.Time, *Gadget)",
		"gizmos (Gizmo): StampCreated must be func (*Gizmo) StampCreated(time.Time)",
		"gizmos (Gizmo): StampUpdated must be func (*Gizmo) StampUpdated(time.Time, *Gizmo)",
		"widgets (Widget): StampCreated must be func (*Widget) StampCreated(time.Time)",
		"widgets (Widget): StampUpdated must be func (*Widget) StampUpdated(time.Time, *Widget)",
	})
	c.Check(unlistedDefaults(others, map[string]string{"gone.column": "nothing"}), qt.DeepEquals, []string{
		"gadgets.checked_at defaults to the current time, which never fires: set it where the row is written and list it in writerSetColumns",
		"gadgets.seen_at defaults to the current time, which never fires: set it where the row is written and list it in writerSetColumns",
		"gone.column is listed in writerSetColumns but defaults to nothing",
	})
}

func TestNowDefault(t *testing.T) {
	for _, expr := range []string{"CURRENT_TIMESTAMP", "current_timestamp(3)", "now()", "NOW()", "now", "LOCALTIMESTAMP", "localtimestamp (6)", "clock_timestamp()"} {
		t.Run(expr, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(nowDefault.MatchString(expr), qt.IsTrue)
		})
	}
	for _, expr := range []string{"", "'2020-01-01'", "now() + interval '1 day'", "CURRENT_DATE", "gen_random_uuid()"} {
		t.Run("not "+expr, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(nowDefault.MatchString(expr), qt.IsFalse)
		})
	}
}

// stampedTable is a table with a created_at or updated_at column that needs
// stamping, with the struct fields of those columns.
type stampedTable struct {
	table, structName string
	fields            []string
}

// timestampColumns returns the stamped tables, and the other columns that
// default to the current time, named table.column.
func timestampColumns(db schemamodel.Database) (stamped []stampedTable, others []string) {
	tableOf := make(map[string]string, len(db.Tables))
	for _, table := range db.Tables {
		tableOf[table.StructName] = table.Name
	}
	byStruct := map[string]*stampedTable{}
	for _, field := range db.Fields {
		table, ok := tableOf[field.StructName]
		if !ok {
			continue
		}
		isStamped := slices.Contains(stampedColumns, field.Name)
		required := isStamped && !field.Nullable && field.DefaultExpr == "" && !field.DefaultSet
		if !nowDefault.MatchString(field.DefaultExpr) && !required {
			continue
		}
		if !isStamped {
			others = append(others, table+"."+field.Name)
			continue
		}
		st, ok := byStruct[field.StructName]
		if !ok {
			st = &stampedTable{table: table, structName: field.StructName}
			byStruct[field.StructName] = st
		}
		if !slices.Contains(st.fields, field.FieldName) {
			st.fields = append(st.fields, field.FieldName)
		}
	}
	for _, st := range byStruct {
		stamped = append(stamped, *st)
	}
	slices.SortFunc(stamped, func(a, b stampedTable) int { return strings.Compare(a.table, b.table) })
	slices.Sort(others)
	return stamped, slices.Compact(others)
}

// missingStampers returns a line for each stamped table whose struct does not
// declare StampCreated and StampUpdated with the shape the store asserts, or
// whose methods do not touch one of its stamped fields.
func missingStampers(stamped []stampedTable, files []*ast.File) []string {
	methods := map[string]*ast.FuncDecl{}
	for _, file := range files {
		for _, decl := range file.Decls {
			fn, ok := decl.(*ast.FuncDecl)
			if !ok || fn.Recv == nil || len(fn.Recv.List) != 1 {
				continue
			}
			if name := receiverName(fn.Recv.List[0].Type); name != "" {
				methods[name+"."+fn.Name.Name] = fn
			}
		}
	}

	var problems []string
	for _, st := range stamped {
		created := methods[st.structName+".StampCreated"]
		updated := methods[st.structName+".StampUpdated"]
		prefix := fmt.Sprintf("%s (%s): ", st.table, st.structName)
		if !isStampCreated(created) {
			problems = append(problems, fmt.Sprintf("%sStampCreated must be func (*%s) StampCreated(time.Time)", prefix, st.structName))
		} else {
			for _, field := range missingFields(created, st.fields) {
				problems = append(problems, fmt.Sprintf("%sStampCreated does not set %s", prefix, field))
			}
		}
		if !isStampUpdated(updated, st.structName) {
			problems = append(problems, fmt.Sprintf("%sStampUpdated must be func (*%s) StampUpdated(time.Time, *%s)", prefix, st.structName, st.structName))
		} else {
			for _, field := range missingFields(updated, st.fields) {
				problems = append(problems, fmt.Sprintf("%sStampUpdated does not set %s", prefix, field))
			}
		}
	}
	return problems
}

// unlistedDefaults returns a line for each other current-time column
// missing from listed, and for each listed column that no longer has the
// default.
func unlistedDefaults(others []string, listed map[string]string) []string {
	var problems []string
	for _, column := range others {
		if _, ok := listed[column]; !ok {
			problems = append(problems, column+" defaults to the current time, which never fires: set it where the row is written and list it in writerSetColumns")
		}
	}
	stale := make([]string, 0, len(listed))
	for column := range listed {
		if !slices.Contains(others, column) {
			stale = append(stale, column+" is listed in writerSetColumns but defaults to nothing")
		}
	}
	slices.Sort(stale)
	return append(problems, stale...)
}

// isStampCreated reports whether fn has the shape
// func (*T) StampCreated(time.Time).
func isStampCreated(fn *ast.FuncDecl) bool {
	params, ok := pointerMethodParams(fn)
	return ok && len(params) == 1 && isTimeTime(params[0])
}

// isStampUpdated reports whether fn is
// func (*structName) StampUpdated(time.Time, *structName).
func isStampUpdated(fn *ast.FuncDecl, structName string) bool {
	params, ok := pointerMethodParams(fn)
	if !ok || len(params) != 2 || !isTimeTime(params[0]) {
		return false
	}
	star, ok := params[1].(*ast.StarExpr)
	if !ok {
		return false
	}
	ident, ok := star.X.(*ast.Ident)
	return ok && ident.Name == structName
}

// pointerMethodParams returns the parameter types of fn, one per parameter,
// when fn has a pointer receiver and no results.
func pointerMethodParams(fn *ast.FuncDecl) ([]ast.Expr, bool) {
	if fn == nil || fn.Type.Results != nil && len(fn.Type.Results.List) > 0 {
		return nil, false
	}
	if _, ok := fn.Recv.List[0].Type.(*ast.StarExpr); !ok {
		return nil, false
	}
	var params []ast.Expr
	for _, field := range fn.Type.Params.List {
		for range max(len(field.Names), 1) {
			params = append(params, field.Type)
		}
	}
	return params, true
}

func isTimeTime(expr ast.Expr) bool {
	sel, ok := expr.(*ast.SelectorExpr)
	if !ok {
		return false
	}
	pkg, ok := sel.X.(*ast.Ident)
	return ok && pkg.Name == "time" && sel.Sel.Name == "Time"
}

// missingFields returns the fields fn's body never selects.
func missingFields(fn *ast.FuncDecl, fields []string) []string {
	selected := map[string]bool{}
	ast.Inspect(fn.Body, func(n ast.Node) bool {
		if sel, ok := n.(*ast.SelectorExpr); ok {
			selected[sel.Sel.Name] = true
		}
		return true
	})
	var missing []string
	for _, field := range fields {
		if !selected[field] {
			missing = append(missing, field)
		}
	}
	return missing
}

func receiverName(expr ast.Expr) string {
	if star, ok := expr.(*ast.StarExpr); ok {
		expr = star.X
	}
	if ident, ok := expr.(*ast.Ident); ok {
		return ident.Name
	}
	return ""
}

func parseModelFiles(c *qt.C, dir string) []*ast.File {
	c.Helper()
	entries, err := os.ReadDir(dir)
	c.Assert(err, qt.IsNil)
	fset := token.NewFileSet()
	var files []*ast.File
	for _, entry := range entries {
		name := entry.Name()
		if entry.IsDir() || !strings.HasSuffix(name, ".go") || strings.HasSuffix(name, "_test.go") {
			continue
		}
		file, err := parser.ParseFile(fset, filepath.Join(dir, name), nil, parser.SkipObjectResolution)
		c.Assert(err, qt.IsNil)
		files = append(files, file)
	}
	return files
}
