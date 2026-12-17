package generator

import (
	"os"
	"path/filepath"
	"strings"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"ptah.run/core/platform"
	"ptah.run/migration/migrationfile"
)

// migrationDialect is the dialect every Inventario migration is written for.
const migrationDialect = "postgres"

// ErrNoGeneratedTimeouts is returned when Ptah's postgres descriptor states no
// lock or statement timeout for generated migrations, so there is no value to
// write.
var ErrNoGeneratedTimeouts = errx.NewSentinel("ptah states no generated lock and statement timeouts for postgres")

// EnsureTimeoutDirectives returns sql with a `-- +ptah lock_timeout=` and a
// `-- +ptah statement_timeout=` directive in its header, and reports whether
// it added one.
//
// Ptah writes both only into a file with a statement it lists as waiting for
// a table lock: ALTER TABLE and the trigger changes. A CREATE INDEX, a DROP
// INDEX and a COMMENT ON also wait for a lock on their table, and Ptah writes
// them without the directives. Without lock_timeout such a wait has no limit,
// every later query on the table queues behind it, and the wait never ends in
// the lock_not_available error the migrator retries. The values added are the
// ones Ptah writes (its postgres descriptor's generated timeouts), so a file
// reads the same whichever of the two wrote them.
//
// A file that runs outside a transaction (`-- +ptah no_transaction`) is
// returned as it is. Ptah leaves the timeouts off such a file on purpose: it
// holds a concurrent index build, which the statement timeout would cancel on
// a large table and the lock timeout would stop while it waits for a writer,
// leaving an invalid index. A file with no statement is returned as it is too.
func EnsureTimeoutDirectives(sql string) (string, bool, error) {
	if !hasStatement(sql) {
		return sql, false, nil
	}
	if migrationfile.ParseDirectivesForDialect(sql, migrationDialect)[migrationfile.DirectiveNoTransaction] == "true" {
		return sql, false, nil
	}
	stated, err := migrationfile.ParseTimeoutsForDialect(sql, migrationDialect)
	if err != nil {
		return "", false, errxtrace.Wrap("failed to read the timeout directives", err)
	}
	described, _ := platform.Lookup(migrationDialect)
	timeouts := described.GeneratedTimeouts
	if timeouts.Lock == "" || timeouts.Statement == "" {
		return "", false, errxtrace.Classify(ErrNoGeneratedTimeouts)
	}

	var missing []string
	if !stated.HasLockTimeout {
		missing = append(missing, "-- +ptah lock_timeout="+timeouts.Lock+"\n")
	}
	if !stated.HasStatementTimeout {
		missing = append(missing, "-- +ptah statement_timeout="+timeouts.Statement+"\n")
	}
	if len(missing) == 0 {
		return sql, false, nil
	}

	// The directives go after the leading block of comment lines, where Ptah
	// puts them: below the "generated" header, above the first blank line.
	lines := strings.SplitAfter(sql, "\n")
	header := 0
	for header < len(lines) && strings.HasPrefix(strings.TrimSpace(lines[header]), "--") {
		header++
	}
	if header == 0 {
		missing = append(missing, "\n")
	}
	out := make([]string, 0, len(lines)+len(missing))
	out = append(out, lines[:header]...)
	out = append(out, missing...)
	out = append(out, lines[header:]...)
	return strings.Join(out, ""), true, nil
}

// hasStatement reports whether sql holds a line that is neither blank nor a
// line comment.
func hasStatement(sql string) bool {
	for line := range strings.SplitSeq(sql, "\n") {
		trimmed := strings.TrimSpace(line)
		if trimmed != "" && !strings.HasPrefix(trimmed, "--") {
			return true
		}
	}
	return false
}

// AddTimeoutDirectives applies [EnsureTimeoutDirectives] to each of files and
// returns the base names of the files it changed. Ptah writes every file of a
// migration into the output directory itself, so each file is opened by its
// base name in dir, and nothing outside dir is written.
func AddTimeoutDirectives(dir string, files ...string) ([]string, error) {
	root, err := os.OpenRoot(dir)
	if err != nil {
		return nil, errxtrace.Wrap("failed to open the migration directory", err)
	}
	defer root.Close()

	var changed []string
	for _, file := range files {
		name := filepath.Base(file)
		added, err := addTimeoutDirectivesToFile(root, name)
		if err != nil {
			return nil, err
		}
		if added {
			changed = append(changed, name)
		}
	}
	return changed, nil
}

func addTimeoutDirectivesToFile(root *os.Root, name string) (bool, error) {
	info, err := root.Stat(name)
	if err != nil {
		return false, errxtrace.Wrap("failed to stat the generated migration", err)
	}
	content, err := root.ReadFile(name)
	if err != nil {
		return false, errxtrace.Wrap("failed to read the generated migration", err)
	}
	updated, changed, err := EnsureTimeoutDirectives(string(content))
	if err != nil {
		return false, errxtrace.Wrap("failed to add the timeout directives to "+name, err)
	}
	if !changed {
		return false, nil
	}
	if err := root.WriteFile(name, []byte(updated), info.Mode().Perm()); err != nil {
		return false, errxtrace.Wrap("failed to write the generated migration", err)
	}
	return true, nil
}
