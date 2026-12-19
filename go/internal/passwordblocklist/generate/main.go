// Command generate writes common_passwords.txt.gz, the list of common
// passwords that package passwordblocklist embeds, from the source lists
// named on the command line. The list in the repository is the union of two
// SecLists files at commit 5f007371eecc99c4a2c335b806f78cf5fc03cf57 (see
// ../NOTICE.md for their licenses):
//
//	https://raw.githubusercontent.com/danielmiessler/SecLists/5f007371eecc99c4a2c335b806f78cf5fc03cf57/Passwords/Common-Credentials/xato-net-10-million-passwords-100000.txt
//	https://raw.githubusercontent.com/danielmiessler/SecLists/5f007371eecc99c4a2c335b806f78cf5fc03cf57/Passwords/Common-Credentials/100k-most-used-passwords-NCSC.txt
//
// Download both, then run from the go directory:
//
//	go run ./internal/passwordblocklist/generate \
//	  -o internal/passwordblocklist/common_passwords.txt.gz \
//	  xato-net-10-million-passwords-100000.txt 100k-most-used-passwords-NCSC.txt
//
// Each source is UTF-8 text with one password per line. A line is taken as it
// is, without its line ending: blank lines are skipped, and so are lines that
// are not valid UTF-8. Every entry goes through passwordblocklist.Normalize,
// the form the rule compares a password in; duplicates are dropped and the
// rest are sorted bytewise, one per line. The gzip header carries no file
// name and no time, so the same sources give the same bytes.
package main

import (
	"bufio"
	"bytes"
	"compress/gzip"
	"errors"
	"flag"
	"fmt"
	"os"
	"slices"
	"strings"
	"unicode/utf8"

	"go.5x5.cz/inventario/internal/passwordblocklist"
)

func main() {
	out := flag.String("o", "common_passwords.txt.gz", "output file")
	flag.Parse()
	if flag.NArg() == 0 {
		fmt.Fprintln(os.Stderr, "usage: generate -o common_passwords.txt.gz source.txt...")
		os.Exit(2)
	}
	if err := run(*out, flag.Args()); err != nil {
		fmt.Fprintln(os.Stderr, "generate:", err)
		os.Exit(1)
	}
}

func run(out string, sources []string) error {
	seen := map[string]struct{}{}
	for _, src := range sources {
		n, skipped, err := readSource(src, seen)
		if err != nil {
			return err
		}
		fmt.Fprintf(os.Stderr, "%s: %d entries, %d lines not valid UTF-8 skipped\n", src, n, skipped)
	}

	entries := make([]string, 0, len(seen))
	for e := range seen {
		entries = append(entries, e)
	}
	slices.Sort(entries)

	var buf bytes.Buffer
	zw, err := gzip.NewWriterLevel(&buf, gzip.BestCompression)
	if err != nil {
		return err
	}
	for _, e := range entries {
		if _, err := zw.Write([]byte(e + "\n")); err != nil {
			return err
		}
	}
	if err := zw.Close(); err != nil {
		return err
	}
	// #nosec G306 -- the list is public data, checked into the repository.
	if err := os.WriteFile(out, buf.Bytes(), 0o644); err != nil {
		return err
	}
	fmt.Fprintf(os.Stderr, "%s: %d entries, %d bytes\n", out, len(entries), buf.Len())
	return nil
}

// readSource adds the entries of the file at path to seen. It returns how
// many lines it took and how many it skipped as invalid UTF-8.
func readSource(path string, seen map[string]struct{}) (taken, skipped int, err error) {
	f, err := os.Open(path)
	if err != nil {
		return 0, 0, err
	}
	defer f.Close()

	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 64*1024), 1024*1024)
	for sc.Scan() {
		line := strings.TrimSuffix(sc.Text(), "\r")
		if strings.TrimSpace(line) == "" {
			continue
		}
		if !utf8.ValidString(line) {
			skipped++
			continue
		}
		// A test of passwordblocklist checks that every embedded entry is
		// in this form.
		seen[passwordblocklist.Normalize(line)] = struct{}{}
		taken++
	}
	if err := sc.Err(); err != nil {
		return 0, 0, errors.Join(fmt.Errorf("reading %s", path), err)
	}
	return taken, skipped, nil
}
