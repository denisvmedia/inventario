// Package gatecheck holds the checks the Migrations Lint workflow runs next
// to `ptah migrations lint`, for the parts of the gate Ptah cannot enforce
// itself:
//
//   - every up migration a pull request adds states a lock and a statement
//     timeout no longer than the generator writes ([TimeoutDirectives]);
//   - no migration turns a lint rule off with a `ptah:nolint` comment
//     ([NoLintComments]);
//   - the lint policy turns no rule off with `disabled-rules`, and every
//     `exclude` entry of it names one migration file ([PolicyEntries]);
//   - no Ptah or Atlas project config changes the lint policy outside it
//     ([ProjectConfigs]).
//
// Each check reads files the same way Ptah does: the timeouts through
// Ptah's own directive parser, the policy through the YAML library Ptah
// loads it with.
package gatecheck

import (
	"bufio"
	"bytes"
	"errors"
	"fmt"
	"io/fs"
	"maps"
	"slices"
	"strings"
	"time"

	errxtrace "github.com/go-extras/errx/stacktrace"
	yaml "go.yaml.in/yaml/v3"
	"ptah.run/core/platform"
	"ptah.run/migration/migrationfile"
)

// PolicyFile is the name of the lint policy `ptah migrations lint` loads from
// the migration directory.
const PolicyFile = ".ptah-lint.yaml"

// DownFilesPattern is the one pattern an `exclude` entry may be. It leaves
// out down files only, which a rolling upgrade never runs, and a rule that
// reads down files has no other way to be told to skip them.
const DownFilesPattern = "*.down.sql"

// migrationDialect is the dialect every Inventario migration is written for.
const migrationDialect = "postgres"

// Finding is one thing the gate refuses, in the file it concerns.
type Finding struct {
	// File is the file name, relative to the migration directory.
	File string
	// Message says what is wrong and what to do about it.
	Message string
}

func (f Finding) String() string {
	return f.File + ": " + f.Message
}

// TimeoutDirectives reports each up migration among names that does not
// state both `-- +ptah lock_timeout=` and `-- +ptah statement_timeout=` in
// its directive header, or states a value above the one the generator writes
// (Ptah's generated timeouts for postgres, 3s and 30s), unless exceptions
// names it. A name that is not an up migration is skipped; names are taken
// relative to dir.
//
// Without lock_timeout a migration waits for a busy table without limit, and
// every later query on the table queues behind it; a longer lock_timeout
// holds them that much longer.
func TimeoutDirectives(dir fs.FS, names []string, exceptions map[string]string) ([]Finding, error) {
	limits, err := generatedTimeouts()
	if err != nil {
		return nil, err
	}
	var findings []Finding
	for _, name := range names {
		if !strings.HasSuffix(name, ".up.sql") {
			continue
		}
		if _, ok := exceptions[name]; ok {
			continue
		}
		content, err := fs.ReadFile(dir, name)
		if err != nil {
			return nil, errxtrace.Wrap("failed to read the migration", err)
		}
		stated, err := migrationfile.ParseTimeoutsForDialect(string(content), migrationDialect)
		if err != nil {
			findings = append(findings, Finding{File: name, Message: "the directive header does not parse: " + err.Error()})
			continue
		}
		if message := timeoutProblem(stated, limits); message != "" {
			findings = append(findings, Finding{
				File: name,
				Message: message + "; scripts/generate-migration.sh writes both at those values, and a migration " +
					"that has to run otherwise needs an entry in gatecheck.TimeoutExceptions naming the file and the reason",
			})
		}
	}
	return findings, nil
}

// generatedTimeouts reads the lock and statement timeouts Ptah's generator
// writes for postgres, which are the most the gate accepts.
func generatedTimeouts() (migrationfile.Timeouts, error) {
	described, _ := platform.Lookup(migrationDialect)
	lock, lockErr := time.ParseDuration(described.GeneratedTimeouts.Lock)
	statement, statementErr := time.ParseDuration(described.GeneratedTimeouts.Statement)
	if lockErr != nil || statementErr != nil {
		return migrationfile.Timeouts{}, errxtrace.Wrap("ptah states no usable generated timeouts for postgres",
			errors.Join(lockErr, statementErr))
	}
	return migrationfile.Timeouts{
		LockTimeout:         lock,
		StatementTimeout:    statement,
		HasLockTimeout:      true,
		HasStatementTimeout: true,
	}, nil
}

// timeoutProblem says what is wrong with the timeouts a file states, or
// returns an empty string when nothing is.
func timeoutProblem(stated, limits migrationfile.Timeouts) string {
	var missing []string
	if !stated.HasLockTimeout {
		missing = append(missing, "`-- +ptah lock_timeout=`")
	}
	if !stated.HasStatementTimeout {
		missing = append(missing, "`-- +ptah statement_timeout=`")
	}
	if len(missing) > 0 {
		return "the directive header states no " + strings.Join(missing, " and no ")
	}
	var above []string
	if stated.LockTimeout > limits.LockTimeout {
		above = append(above, fmt.Sprintf("lock_timeout=%s is above %s", stated.LockTimeout, limits.LockTimeout))
	}
	if stated.StatementTimeout > limits.StatementTimeout {
		above = append(above, fmt.Sprintf("statement_timeout=%s is above %s", stated.StatementTimeout, limits.StatementTimeout))
	}
	return strings.Join(above, " and ")
}

// ExceptionEntries reports each entry of exceptions that does not name an up
// migration in dir or gives no reason.
func ExceptionEntries(dir fs.FS, exceptions map[string]string) ([]Finding, error) {
	var findings []Finding
	for _, name := range slices.Sorted(maps.Keys(exceptions)) {
		exists, err := fileExists(dir, name)
		if err != nil {
			return nil, err
		}
		switch {
		case !strings.HasSuffix(name, ".up.sql") || !exists:
			findings = append(findings, Finding{
				File:    name,
				Message: "gatecheck.TimeoutExceptions names a file that is not an up migration in the directory",
			})
		case strings.TrimSpace(exceptions[name]) == "":
			findings = append(findings, Finding{
				File:    name,
				Message: "gatecheck.TimeoutExceptions gives no reason for this file",
			})
		}
	}
	return findings, nil
}

// noLintMarkers are the comment markers that turn lint rules off inside a
// migration file. Ptah reads `ptah:nolint` and refuses `atlas:nolint`; both
// are matched without regard to case, as Ptah matches them.
var noLintMarkers = []string{"ptah:nolint", "atlas:nolint"}

// NoLintComments reports every line of every SQL file in dir that carries a
// `ptah:nolint` or `atlas:nolint` comment. Generated migrations never carry
// one, so a suppression means a hand-edited file; an accepted finding is an
// `exclude` entry in the lint policy instead, which names the file and the
// reason where review reads it.
func NoLintComments(dir fs.FS) ([]Finding, error) {
	names, err := fs.Glob(dir, "*.sql")
	if err != nil {
		return nil, errxtrace.Wrap("failed to list the migrations", err)
	}
	var findings []Finding
	for _, name := range names {
		content, err := fs.ReadFile(dir, name)
		if err != nil {
			return nil, errxtrace.Wrap("failed to read the migration", err)
		}
		scanner := bufio.NewScanner(bytes.NewReader(content))
		scanner.Buffer(make([]byte, 0, 64*1024), len(content)+1)
		for line := 1; scanner.Scan(); line++ {
			lower := strings.ToLower(scanner.Text())
			for _, marker := range noLintMarkers {
				if strings.Contains(lower, marker) {
					findings = append(findings, Finding{
						File: name,
						Message: fmt.Sprintf("line %d has a %s comment, which turns a lint rule off inside the migration; "+
							"an accepted finding is an exclude entry in %s naming the file and the reason", line, marker, PolicyFile),
					})
				}
			}
		}
		if err := scanner.Err(); err != nil {
			return nil, errxtrace.Wrap("failed to scan the migration", err)
		}
	}
	return findings, nil
}

// lintPolicy is the part of the lint policy this package reads. The decoder
// is not strict: Ptah refuses an unknown key itself when it loads the file.
type lintPolicy struct {
	DisabledRules []string `yaml:"disabled-rules"`
	Rules         map[string]struct {
		Exclude []string `yaml:"exclude"`
	} `yaml:"rules"`
}

// PolicyEntries reports each `disabled-rules` entry of the lint policy in dir,
// and every `exclude` entry that is not the name of a file in dir.
//
// A disabled rule, or a category such as `destructive`, is off for every
// migration. A pattern such as `179*.up.sql` turns its rule off for every
// migration it matches, present and future; the one pattern accepted is
// [DownFilesPattern]. A rule that should report without failing the gate gets
// a severity below error under `rules:` instead. A missing policy is an
// error.
func PolicyEntries(dir fs.FS) ([]Finding, error) {
	raw, err := fs.ReadFile(dir, PolicyFile)
	if err != nil {
		return nil, errxtrace.Wrap("failed to read the lint policy", err)
	}
	var policy lintPolicy
	if err := yaml.Unmarshal(raw, &policy); err != nil {
		return nil, errxtrace.Wrap("failed to parse the lint policy", err)
	}
	var findings []Finding
	for _, rule := range policy.DisabledRules {
		findings = append(findings, Finding{
			File: PolicyFile,
			Message: fmt.Sprintf("disabled-rules entry %q turns the rule off for every migration; "+
				"an exception names one migration file under the rule's exclude", rule),
		})
	}
	for _, rule := range slices.Sorted(maps.Keys(policy.Rules)) {
		for _, entry := range policy.Rules[rule].Exclude {
			message, err := excludeEntryProblem(dir, entry)
			if err != nil {
				return nil, err
			}
			if message != "" {
				findings = append(findings, Finding{
					File:    PolicyFile,
					Message: fmt.Sprintf("rules.%s.exclude entry %q %s", rule, entry, message),
				})
			}
		}
	}
	return findings, nil
}

// excludeEntryProblem says what is wrong with one exclude entry, or returns
// an empty string when nothing is.
func excludeEntryProblem(dir fs.FS, entry string) (string, error) {
	if entry == DownFilesPattern {
		return "", nil
	}
	if strings.ContainsAny(entry, `*?[]\`) {
		return "is a pattern; an exception names one migration file, so a later migration cannot fall under it unread", nil
	}
	if strings.Contains(entry, "/") {
		return "is a path; an exception names one file of the migration directory", nil
	}
	exists, err := fileExists(dir, entry)
	if err != nil {
		return "", err
	}
	if !exists {
		return "names no file in the migration directory", nil
	}
	return "", nil
}

func fileExists(dir fs.FS, name string) (bool, error) {
	if !fs.ValidPath(name) {
		return false, nil
	}
	info, err := fs.Stat(dir, name)
	if errors.Is(err, fs.ErrNotExist) {
		return false, nil
	}
	if err != nil {
		return false, errxtrace.Wrap("failed to stat "+name, err)
	}
	return info.Mode().IsRegular(), nil
}
