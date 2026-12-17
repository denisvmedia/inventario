package gatecheck

import (
	"flag"
	"fmt"
	"io"
	"os"
	"path"
	"slices"
)

// Run is the command line of the gate check:
//
//	gatecheck [--dir DIR] [--lint-dir DIR] [--repo-root DIR]
//	          [--format text|github-actions] [UP_FILE...]
//
// It runs [NoLintComments] and [PolicyEntries] over the whole migration
// directory, [ExceptionEntries] over [TimeoutExceptions], [ProjectConfigs]
// over the directory Migrations Lint runs Ptah in and the repository root,
// and [TimeoutDirectives] over the files named on the command line: the
// migrations the pull request adds, as paths or as names in DIR. The default
// directories are the ones the workflow uses, run from go/. It writes one line
// per finding to stdout and returns 0 when there is none, 1 when there is
// one, and 2 when the check could not run.
func Run(args []string, stdout, stderr io.Writer) int {
	flags := flag.NewFlagSet("gatecheck", flag.ContinueOnError)
	flags.SetOutput(stderr)
	dirPath := flags.String("dir", "./schema/migrations/_sqldata", "migration directory")
	lintDir := flags.String("lint-dir", ".", "directory Migrations Lint runs Ptah in")
	repoRoot := flags.String("repo-root", "..", "repository root")
	format := flags.String("format", "text", "output format: text or github-actions")
	if err := flags.Parse(args); err != nil {
		return 2
	}
	if *format != "text" && *format != "github-actions" {
		fmt.Fprintf(stderr, "gatecheck: unknown format %q\n", *format)
		return 2
	}

	findings, err := check(*dirPath, flags.Args())
	if err == nil {
		var configs []Finding
		configs, err = ProjectConfigs(*lintDir, *repoRoot)
		findings = append(findings, configs...)
	}
	if err != nil {
		fmt.Fprintf(stderr, "gatecheck: %v\n", err)
		return 2
	}
	for _, finding := range findings {
		line := finding.String()
		if *format == "github-actions" {
			line = "::error title=Migrations gate::" + line
		}
		fmt.Fprintln(stdout, line)
	}
	if len(findings) > 0 {
		return 1
	}
	return 0
}

// check runs the checks of the migration directory and names each finding's
// file by its path.
func check(dirPath string, files []string) ([]Finding, error) {
	dir := os.DirFS(dirPath)
	exceptions := TimeoutExceptions()
	names := make([]string, 0, len(files))
	for _, file := range files {
		names = append(names, path.Base(file))
	}
	slices.Sort(names)

	var findings []Finding
	for _, run := range []func() ([]Finding, error){
		func() ([]Finding, error) { return NoLintComments(dir) },
		func() ([]Finding, error) { return PolicyEntries(dir) },
		func() ([]Finding, error) { return ExceptionEntries(dir, exceptions) },
		func() ([]Finding, error) { return TimeoutDirectives(dir, names, exceptions) },
	} {
		found, err := run()
		if err != nil {
			return nil, err
		}
		for _, finding := range found {
			finding.File = path.Join(dirPath, finding.File)
			findings = append(findings, finding)
		}
	}
	return findings, nil
}
