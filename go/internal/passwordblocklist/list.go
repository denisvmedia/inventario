package passwordblocklist

import (
	"bufio"
	"bytes"
	"compress/gzip"
	_ "embed"
	"errors"
	"fmt"
	"hash/maphash"
	"io"
	"os"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"unicode/utf8"
)

// commonPasswordsGz is the union of the SecLists xato top 100,000 list and
// the UK NCSC top 100,000 list, normalized, de-duplicated and sorted, one
// entry per line. The generate command writes it; NOTICE.md names the
// sources and their licenses.
//
//go:embed common_passwords.txt.gz
var commonPasswordsGz []byte

// An entry is kept as a 64-bit hash, 8 bytes, in a sorted slice: 1.2 MB for
// the embedded list, and an external list of ten million entries takes 80
// MB. Two different passwords share a hash with a chance of about one in
// 2^64 per entry, so a false match is as good as impossible; the seed is
// random per process, so nobody can look for a password that collides.
var seed = maphash.MakeSeed()

func hash(s string) uint64 {
	return maphash.String(seed, s)
}

// externalHashes holds the list LoadFile read, or nil.
var externalHashes atomic.Pointer[[]uint64]

// embedded returns the hashes of the embedded list, decoding it on the
// first call. The list is part of the binary, so one that does not decode
// is a broken build: every call panics, never only the first.
var embedded = sync.OnceValue(func() []uint64 {
	zr, err := gzip.NewReader(bytes.NewReader(commonPasswordsGz))
	if err != nil {
		panic(fmt.Sprintf("passwordblocklist: the embedded list does not decode: %v", err))
	}
	hashes, err := readHashes(zr, false)
	if err != nil {
		panic(fmt.Sprintf("passwordblocklist: the embedded list does not decode: %v", err))
	}
	return hashes
})

// inList reports whether s, already normalized, is on the embedded list or
// on the list LoadFile read.
func inList(s string) bool {
	h := hash(s)
	if _, ok := slices.BinarySearch(embedded(), h); ok {
		return true
	}
	if ext := externalHashes.Load(); ext != nil {
		if _, ok := slices.BinarySearch(*ext, h); ok {
			return true
		}
	}
	return false
}

// LoadFile reads a list of passwords to refuse in addition to the embedded
// list: UTF-8 text, one password per line. Blank lines and lines that are
// not valid UTF-8 are skipped. A file whose name ends in .gz is read through
// gzip. Each entry is compared the way the embedded ones are, after
// Normalize. LoadFile returns how many distinct entries the file holds; it
// replaces the list an earlier call loaded.
func LoadFile(path string) (int, error) {
	f, err := os.Open(path)
	if err != nil {
		return 0, err
	}
	defer f.Close()

	var r io.Reader = f
	if strings.HasSuffix(strings.ToLower(path), ".gz") {
		zr, err := gzip.NewReader(f)
		if err != nil {
			return 0, fmt.Errorf("%s: %w", path, err)
		}
		defer zr.Close()
		r = zr
	}
	hashes, err := readHashes(r, true)
	if err != nil {
		return 0, fmt.Errorf("%s: %w", path, err)
	}
	externalHashes.Store(&hashes)
	return len(hashes), nil
}

// UnloadFile drops the list LoadFile read, leaving the embedded list alone.
func UnloadFile() {
	externalHashes.Store(nil)
}

// maxEntryBytes bounds a line of a list. No password the rule accepts
// normalizes to more than this, so a longer line is skipped rather than
// held in memory.
const maxEntryBytes = 4096

// readHashes returns the sorted, distinct hashes of the lines of r. With
// normalize, each line goes through Normalize first; the embedded list is
// normalized already.
//
//revive:disable-next-line:flag-parameter // the two lists differ only in whether a line still needs Normalize.
func readHashes(r io.Reader, normalize bool) ([]uint64, error) {
	br := bufio.NewReaderSize(r, 64*1024)
	var hashes []uint64
	for first := true; ; first = false {
		line, err := readLine(br)
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			return nil, err
		}
		if first {
			line = strings.TrimPrefix(line, "\uFEFF")
		}
		if strings.TrimSpace(line) == "" || !utf8.ValidString(line) {
			continue
		}
		if normalize {
			line = Normalize(line)
		}
		hashes = append(hashes, hash(line))
	}
	slices.Sort(hashes)
	return slices.Clip(slices.Compact(hashes)), nil
}

// readLine returns the next line of br without its line ending, and io.EOF
// when there is none. A line over maxEntryBytes comes back empty, so the
// caller skips it.
func readLine(br *bufio.Reader) (string, error) {
	var line []byte
	tooLong := false
	for {
		chunk, isPrefix, err := br.ReadLine()
		if err != nil {
			return "", err
		}
		if !tooLong {
			line = append(line, chunk...)
			tooLong = len(line) > maxEntryBytes
		}
		if !isPrefix {
			if tooLong {
				return "", nil
			}
			return string(line), nil
		}
	}
}
