package gatecheck_test

import (
	"bytes"
	"os"
	"testing"
	"testing/fstest"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/schema/migrations/gatecheck"
)

// realMigrations is the migration directory the gate checks in CI.
const realMigrations = "../_sqldata"

func files(findings []gatecheck.Finding) []string {
	names := make([]string, 0, len(findings))
	for _, finding := range findings {
		names = append(names, finding.File)
	}
	return names
}

func TestNoLintComments_AcceptsCleanDirectory(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.NoLintComments(os.DirFS("testdata/clean"))
	c.Assert(err, qt.IsNil)
	c.Assert(findings, qt.HasLen, 0)
}

func TestNoLintComments_AcceptsRealMigrations(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.NoLintComments(os.DirFS(realMigrations))
	c.Assert(err, qt.IsNil)
	c.Assert(findings, qt.HasLen, 0)
}

func TestNoLintComments_RefusesSuppressions(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.NoLintComments(os.DirFS("testdata/nolint"))
	c.Assert(err, qt.IsNil)
	c.Assert(files(findings), qt.DeepEquals, []string{
		"1700000001_drop_note.down.sql",
		"1700000001_drop_note.up.sql",
	})
	c.Assert(findings[0].Message, qt.Matches, `line 7 has a ptah:nolint comment.*`)
	c.Assert(findings[1].Message, qt.Matches, `line 7 has a ptah:nolint comment.*`)
}

func TestPolicyEntries_AcceptsFileNamesAndDownPattern(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.PolicyEntries(os.DirFS("testdata/clean"))
	c.Assert(err, qt.IsNil)
	c.Assert(findings, qt.HasLen, 0)
}

func TestPolicyEntries_AcceptsRealPolicy(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.PolicyEntries(os.DirFS(realMigrations))
	c.Assert(err, qt.IsNil)
	c.Assert(findings, qt.HasLen, 0)
}

func TestPolicyEntries_RefusesPatternsAndPaths(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.PolicyEntries(os.DirFS("testdata/exclude_pattern"))
	c.Assert(err, qt.IsNil)
	c.Assert(findings, qt.HasLen, 2)
	c.Assert(findings[0].File, qt.Equals, gatecheck.PolicyFile)
	c.Assert(findings[0].Message, qt.Matches, `rules\.destructive/drop-column\.exclude entry "17000000\*\.up\.sql" is a pattern.*`)
	c.Assert(findings[1].Message, qt.Matches, `rules\.rollout/rename\.exclude entry "legacy/1700000001_drop_note\.up\.sql" is a path.*`)
}

func TestPolicyEntries_RefusesUnknownFile(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.PolicyEntries(os.DirFS("testdata/exclude_unknown"))
	c.Assert(err, qt.IsNil)
	c.Assert(findings, qt.HasLen, 1)
	c.Assert(findings[0].Message, qt.Equals,
		`rules.destructive/drop-column.exclude entry "1700000009_drop_gone.up.sql" names no file in the migration directory`)
}

func TestPolicyEntries_RefusesDisabledRules(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.PolicyEntries(os.DirFS("testdata/disabled_rules"))
	c.Assert(err, qt.IsNil)
	c.Assert(findings, qt.HasLen, 2)
	c.Assert(findings[0].Message, qt.Matches, `disabled-rules entry "destructive/drop-column" turns the rule off for every migration;.*`)
	c.Assert(findings[1].Message, qt.Matches, `disabled-rules entry "locking" turns the rule off for every migration;.*`)
}

func TestPolicyEntries_MissingPolicy(t *testing.T) {
	c := qt.New(t)

	_, err := gatecheck.PolicyEntries(fstest.MapFS{})
	c.Assert(err, qt.ErrorMatches, `failed to read the lint policy.*`)
}

func TestTimeoutDirectives_AcceptsStatedAndAllowed(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.TimeoutDirectives(os.DirFS("testdata/timeouts"), []string{
		"1700000000_both.up.sql",
		"1700000002_none.down.sql",
		"1700000003_concurrent_index.up.sql",
	}, map[string]string{
		"1700000003_concurrent_index.up.sql": "builds an index concurrently, which the statement timeout would cancel",
	})
	c.Assert(err, qt.IsNil)
	c.Assert(findings, qt.HasLen, 0)
}

func TestTimeoutDirectives_RefusesMissingDirectives(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.TimeoutDirectives(os.DirFS("testdata/timeouts"), []string{
		"1700000000_both.up.sql",
		"1700000001_lock_only.up.sql",
		"1700000002_none.up.sql",
		"1700000003_concurrent_index.up.sql",
		"1700000004_after_statement.up.sql",
		"1700000005_bad_value.up.sql",
	}, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(files(findings), qt.DeepEquals, []string{
		"1700000001_lock_only.up.sql",
		"1700000002_none.up.sql",
		"1700000003_concurrent_index.up.sql",
		"1700000004_after_statement.up.sql",
		"1700000005_bad_value.up.sql",
	})
	c.Assert(findings[0].Message, qt.Matches, "the directive header states no `-- \\+ptah statement_timeout=`;.*")
	c.Assert(findings[1].Message, qt.Matches,
		"the directive header states no `-- \\+ptah lock_timeout=` and no `-- \\+ptah statement_timeout=`;.*")
	c.Assert(findings[3].Message, qt.Matches,
		"the directive header states no `-- \\+ptah lock_timeout=` and no `-- \\+ptah statement_timeout=`;.*")
	c.Assert(findings[4].Message, qt.Matches, "the directive header does not parse: .*lock_timeout.*")
}

func TestTimeoutDirectives_MissingFile(t *testing.T) {
	c := qt.New(t)

	_, err := gatecheck.TimeoutDirectives(os.DirFS("testdata/timeouts"), []string{"1700000009_gone.up.sql"}, nil)
	c.Assert(err, qt.ErrorMatches, `failed to read the migration.*`)
}

func TestAllowedEntries_AcceptsUpMigrationWithReason(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.AllowedEntries(os.DirFS("testdata/timeouts"), map[string]string{
		"1700000003_concurrent_index.up.sql": "builds an index concurrently, which the statement timeout would cancel",
	})
	c.Assert(err, qt.IsNil)
	c.Assert(findings, qt.HasLen, 0)
}

func TestAllowedEntries_AcceptsRealAllowlist(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.AllowedEntries(os.DirFS(realMigrations), gatecheck.AllowedWithoutTimeouts())
	c.Assert(err, qt.IsNil)
	c.Assert(findings, qt.HasLen, 0)
}

func TestAllowedEntries_RefusesUnknownFilesAndMissingReasons(t *testing.T) {
	c := qt.New(t)

	findings, err := gatecheck.AllowedEntries(os.DirFS("testdata/timeouts"), map[string]string{
		"1700000002_none.down.sql":           "a down file",
		"1700000003_concurrent_index.up.sql": " ",
		"1700000009_gone.up.sql":             "no such file",
		"17000000*.up.sql":                   "a pattern",
	})
	c.Assert(err, qt.IsNil)
	c.Assert(files(findings), qt.DeepEquals, []string{
		"17000000*.up.sql",
		"1700000002_none.down.sql",
		"1700000003_concurrent_index.up.sql",
		"1700000009_gone.up.sql",
	})
	c.Assert(findings[2].Message, qt.Equals, "gatecheck.AllowedWithoutTimeouts gives no reason for this file")
}

func TestRun_AcceptsCleanDirectory(t *testing.T) {
	c := qt.New(t)

	var stdout, stderr bytes.Buffer
	code := gatecheck.Run([]string{
		"--dir", "testdata/clean",
		"testdata/clean/1700000000_create_widgets.up.sql",
		"1700000001_drop_note.up.sql",
		"1700000001_drop_note.down.sql",
	}, &stdout, &stderr)
	c.Assert(code, qt.Equals, 0, qt.Commentf("stdout: %s\nstderr: %s", stdout.String(), stderr.String()))
	c.Assert(stdout.String(), qt.Equals, "")
}

func TestRun_ReportsFindingsForGitHubActions(t *testing.T) {
	c := qt.New(t)

	var stdout, stderr bytes.Buffer
	code := gatecheck.Run([]string{
		"--dir", "testdata/timeouts",
		"--format", "github-actions",
		"1700000000_both.up.sql",
		"1700000002_none.up.sql",
	}, &stdout, &stderr)
	c.Assert(code, qt.Equals, 1)
	c.Assert(stdout.String(), qt.Matches,
		"::error title=Migrations gate::testdata/timeouts/1700000002_none\\.up\\.sql: the directive header states no .*\n")
}

func TestRun_RefusesEachBypass(t *testing.T) {
	for _, dir := range []string{
		"testdata/nolint",
		"testdata/disabled_rules",
		"testdata/exclude_pattern",
		"testdata/exclude_unknown",
	} {
		t.Run(dir, func(t *testing.T) {
			c := qt.New(t)

			var stdout, stderr bytes.Buffer
			c.Assert(gatecheck.Run([]string{"--dir", dir}, &stdout, &stderr), qt.Equals, 1)
			c.Assert(stdout.String(), qt.Not(qt.Equals), "")
		})
	}
}

func TestRun_UnknownFormat(t *testing.T) {
	c := qt.New(t)

	var stdout, stderr bytes.Buffer
	c.Assert(gatecheck.Run([]string{"--format", "sarif"}, &stdout, &stderr), qt.Equals, 2)
	c.Assert(stderr.String(), qt.Equals, "gatecheck: unknown format \"sarif\"\n")
}

func TestRun_MissingFile(t *testing.T) {
	c := qt.New(t)

	var stdout, stderr bytes.Buffer
	code := gatecheck.Run([]string{"--dir", "testdata/timeouts", "1700000009_gone.up.sql"}, &stdout, &stderr)
	c.Assert(code, qt.Equals, 2)
	c.Assert(stderr.String(), qt.Matches, "gatecheck: failed to read the migration.*\n")
}
