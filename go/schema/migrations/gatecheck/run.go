package gatecheck

import (
	"flag"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path"
	"slices"
)

// Run is the command line of the gate check:
//
//	gatecheck [--dir DIR] [--format text|github-actions] [UP_FILE...]
//
// It runs [NoLintComments] and [ExcludeEntries] over the whole migration
// directory, [AllowedEntries] over [AllowedWithoutTimeouts], and
// [TimeoutDirectives] over the files named on the command line: the
// migrations the pull request adds, as paths or as names in DIR. It writes one
// line per finding to stdout and returns 0 when there is none, 1 when there
// is one, and 2 when the check could not run.
func Run(args []string, stdout, stderr io.Writer) int {
	flags := flag.NewFlagSet("gatecheck", flag.ContinueOnError)
	flags.SetOutput(stderr)
	dirPath := flags.String("dir", "./schema/migrations/_sqldata", "migration directory")
	format := flags.String("format", "text", "output format: text or github-actions")
	if err := flags.Parse(args); err != nil {
		return 2
	}
	if *format != "text" && *format != "github-actions" {
		fmt.Fprintf(stderr, "gatecheck: unknown format %q\n", *format)
		return 2
	}

	findings, err := check(os.DirFS(*dirPath), flags.Args())
	if err != nil {
		fmt.Fprintf(stderr, "gatecheck: %v\n", err)
		return 2
	}
	for _, finding := range findings {
		line := path.Join(*dirPath, finding.File) + ": " + finding.Message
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

func check(dir fs.FS, files []string) ([]Finding, error) {
	allowed := AllowedWithoutTimeouts()
	names := make([]string, 0, len(files))
	for _, file := range files {
		names = append(names, path.Base(file))
	}
	slices.Sort(names)

	var findings []Finding
	for _, run := range []func() ([]Finding, error){
		func() ([]Finding, error) { return NoLintComments(dir) },
		func() ([]Finding, error) { return ExcludeEntries(dir) },
		func() ([]Finding, error) { return AllowedEntries(dir, allowed) },
		func() ([]Finding, error) { return TimeoutDirectives(dir, names, allowed) },
	} {
		found, err := run()
		if err != nil {
			return nil, err
		}
		findings = append(findings, found...)
	}
	return findings, nil
}
