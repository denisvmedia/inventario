package passwordblocklist_test

import (
	"bytes"
	"compress/gzip"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/internal/passwordblocklist"
)

// The generate command writes the embedded list; these are the properties
// the lookup relies on: one normalized entry per line, sorted, no duplicate.
func TestEmbeddedList_IsNormalizedSortedAndUnique(t *testing.T) {
	c := qt.New(t)
	gz, err := os.ReadFile("common_passwords.txt.gz")
	c.Assert(err, qt.IsNil)
	zr, err := gzip.NewReader(bytes.NewReader(gz))
	c.Assert(err, qt.IsNil)
	data, err := io.ReadAll(zr)
	c.Assert(err, qt.IsNil)

	c.Assert(strings.HasSuffix(string(data), "\n"), qt.IsTrue)
	entries := strings.Split(strings.TrimSuffix(string(data), "\n"), "\n")
	c.Assert(len(entries) > 140000, qt.IsTrue, qt.Commentf("%d entries", len(entries)))
	for i, e := range entries {
		c.Assert(e, qt.Not(qt.Equals), "", qt.Commentf("line %d", i+1))
		c.Assert(passwordblocklist.Normalize(e), qt.Equals, e, qt.Commentf("line %d", i+1))
		if i > 0 && entries[i-1] >= e {
			c.Fatalf("line %d: %q does not sort after %q", i+1, e, entries[i-1])
		}
	}
}

func TestLoadFile_AddsEntries(t *testing.T) {
	c := qt.New(t)
	t.Cleanup(passwordblocklist.UnloadFile)
	path := filepath.Join(t.TempDir(), "extra.txt")
	content := "\uFEFFKangarooJumps\r\n\n   \nplatypus-swims\nplatypus-swims\n" + strings.Repeat("x", 5000) + "\nlast-line-no-newline"
	c.Assert(os.WriteFile(path, []byte(content), 0o600), qt.IsNil)

	c.Assert(passwordblocklist.Check("KangarooJumps", "", ""), qt.Equals, passwordblocklist.Accepted)

	n, err := passwordblocklist.LoadFile(path)
	c.Assert(err, qt.IsNil)
	c.Assert(n, qt.Equals, 3)
	c.Assert(passwordblocklist.Check("kangaroojumps", "", ""), qt.Equals, passwordblocklist.Common)
	c.Assert(passwordblocklist.Check("Platypus-Swims2024", "", ""), qt.Equals, passwordblocklist.Common)
	c.Assert(passwordblocklist.Check("last-line-no-newline", "", ""), qt.Equals, passwordblocklist.Common)
	// The embedded list still applies.
	c.Assert(passwordblocklist.Check("Password123", "", ""), qt.Equals, passwordblocklist.Common)
}

func TestLoadFile_ReadsGzip(t *testing.T) {
	c := qt.New(t)
	t.Cleanup(passwordblocklist.UnloadFile)
	var buf bytes.Buffer
	zw := gzip.NewWriter(&buf)
	_, err := zw.Write([]byte("wombat-digs\n"))
	c.Assert(err, qt.IsNil)
	c.Assert(zw.Close(), qt.IsNil)
	path := filepath.Join(t.TempDir(), "extra.TXT.GZ")
	c.Assert(os.WriteFile(path, buf.Bytes(), 0o600), qt.IsNil)

	n, err := passwordblocklist.LoadFile(path)
	c.Assert(err, qt.IsNil)
	c.Assert(n, qt.Equals, 1)
	c.Assert(passwordblocklist.Check("wombat-digs", "", ""), qt.Equals, passwordblocklist.Common)
}

func TestLoadFile_ReplacesTheEarlierFile(t *testing.T) {
	c := qt.New(t)
	t.Cleanup(passwordblocklist.UnloadFile)
	dir := t.TempDir()
	first := filepath.Join(dir, "first.txt")
	second := filepath.Join(dir, "second.txt")
	c.Assert(os.WriteFile(first, []byte("echidna-sleeps\n"), 0o600), qt.IsNil)
	c.Assert(os.WriteFile(second, []byte("quokka-smiles\n"), 0o600), qt.IsNil)

	_, err := passwordblocklist.LoadFile(first)
	c.Assert(err, qt.IsNil)
	_, err = passwordblocklist.LoadFile(second)
	c.Assert(err, qt.IsNil)
	c.Assert(passwordblocklist.Check("echidna-sleeps", "", ""), qt.Equals, passwordblocklist.Accepted)
	c.Assert(passwordblocklist.Check("quokka-smiles", "", ""), qt.Equals, passwordblocklist.Common)

	passwordblocklist.UnloadFile()
	c.Assert(passwordblocklist.Check("quokka-smiles", "", ""), qt.Equals, passwordblocklist.Accepted)
}

func TestLoadFile_MissingFile(t *testing.T) {
	c := qt.New(t)
	_, err := passwordblocklist.LoadFile(filepath.Join(t.TempDir(), "missing.txt"))
	c.Assert(err, qt.ErrorIs, os.ErrNotExist)
}

func TestLoadFile_BrokenGzip(t *testing.T) {
	c := qt.New(t)
	path := filepath.Join(t.TempDir(), "broken.gz")
	c.Assert(os.WriteFile(path, []byte("this is not a gzip stream"), 0o600), qt.IsNil)
	_, err := passwordblocklist.LoadFile(path)
	c.Assert(err, qt.ErrorMatches, `.*broken\.gz: gzip: invalid header`)
}
