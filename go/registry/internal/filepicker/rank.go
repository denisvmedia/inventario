// Package filepicker ranks attachment candidates identically in both stores.
package filepicker

import (
	"cmp"
	"slices"
	"strings"
	"time"
	"unicode"

	"golang.org/x/text/cases"
	"golang.org/x/text/unicode/norm"

	"go.5x5.cz/inventario/internal/filekit"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

type hit struct {
	id      string
	created time.Time
	score   int
	linked  bool
}

// Ranking keeps only the sort keys, never whole files or their links.
type Ranking struct {
	search   string
	runes    []rune
	tagSlugs map[string]bool
	hits     []hit
}

func New(query registry.AttachmentQuery) *Ranking {
	r := &Ranking{search: fold(query.Search), tagSlugs: make(map[string]bool)}
	r.runes = []rune(r.search)
	for slug, label := range query.TagLabels {
		if strings.Contains(fold(label), r.search) {
			r.tagSlugs[slug] = true
		}
	}
	return r
}

// Add scores the best field once. Repeating a word on multiple links or
// tags must never outrank an exact filename.
func (r *Ranking) Add(f *models.FileEntity, linked bool, names []string) {
	score := 0
	if r.search != "" {
		score = r.score(f, names)
		if score == 0 {
			return
		}
	}
	r.hits = append(r.hits, hit{f.ID, f.CreatedAt, score, linked})
}

func (r *Ranking) Page(offset, limit int) ([]string, int) {
	slices.SortFunc(r.hits, func(a, b hit) int {
		if a.score != b.score {
			return cmp.Compare(b.score, a.score)
		}
		if a.linked != b.linked {
			if a.linked {
				return 1
			}
			return -1
		}
		return cmp.Or(b.created.Compare(a.created), cmp.Compare(b.id, a.id))
	})
	total := len(r.hits)
	start := min(max(offset, 0), total)
	count := min(max(limit, 0), total-start)
	ids := make([]string, count)
	for i := range ids {
		ids[i] = r.hits[start+i].id
	}
	return ids, total
}

func fold(s string) string {
	s = cases.Fold().String(strings.TrimSpace(s))
	folded := strings.Map(func(r rune) rune {
		if unicode.Is(unicode.Mn, r) {
			return -1
		}
		return r
	}, norm.NFD.String(s))
	if folded == "" {
		return s
	}
	return folded
}

// Uploads keep a MIME-derived extension, so the exact spelling the user
// supplied is not necessarily available.
func canonicalExt(name string) string {
	for _, pair := range [][2]string{{".jpeg", ".jpg"}, {".tiff", ".tif"}, {".htm", ".html"}} {
		if stem, ok := strings.CutSuffix(name, pair[0]); ok {
			return stem + pair[1]
		}
	}
	return name
}

func (r *Ranking) score(f *models.FileEntity, names []string) int {
	q := r.search
	title := fold(f.Title)
	var filename, stem string
	if f.File != nil && f.Path != "" {
		filename = fold(filekit.DownloadName(f.Path, f.Ext))
		stem = strings.TrimSuffix(filename, fold(f.Ext))
	}
	if best := nameScore(q, title, filename, stem); best > 0 {
		return best
	}
	contains := func(s string) bool { return strings.Contains(fold(s), q) }
	if contains(f.Description) || contains(string(f.Category)) || contains(string(f.Type)) || slices.ContainsFunc(names, contains) {
		return 2
	}
	for _, tag := range f.Tags {
		if r.tagSlugs[tag] || contains(tag) {
			return 2
		}
	}
	// A typo in a long name is useful, but a one-letter difference in a
	// short code or in an extension by itself produces too many false hits.
	if len(r.runes) >= 5 && (oneEdit(r.runes, stem) || oneEdit(r.runes, title) || oneEdit(r.runes, filename)) {
		return 1
	}
	return 0
}

func nameScore(q, title, filename, stem string) int {
	best := 0
	for _, field := range []string{title, filename, stem} {
		switch {
		case field == q:
			return 5
		case strings.HasPrefix(field, q):
			best = max(best, 4)
		case strings.Contains(field, q):
			best = max(best, 3)
		}
	}
	// Match an equivalent extension even when only the end of the
	// filename was typed. Keep the title and stem literal.
	if filename != "" {
		name, search := canonicalExt(filename), canonicalExt(q)
		if name == search {
			return 5
		}
		if strings.Contains(name, search) {
			best = max(best, 3)
		}
	}
	return best
}

// oneEdit accepts one insertion, deletion, substitution or adjacent
// transposition. Trim the common prefix first to keep the check linear.
func oneEdit(x []rune, field string) bool {
	if len(x) > len(field)+1 {
		return false
	}
	y := []rune(field)
	if len(x) > len(y)+1 || len(y) > len(x)+1 {
		return false
	}
	for len(x) > 0 && len(y) > 0 && x[0] == y[0] {
		x, y = x[1:], y[1:]
	}
	if len(x) == 0 || len(y) == 0 {
		return len(x)+len(y) == 1
	}
	if slices.Equal(x[1:], y) || slices.Equal(x, y[1:]) || slices.Equal(x[1:], y[1:]) {
		return true
	}
	return len(x) >= 2 && len(y) >= 2 && x[0] == y[1] && x[1] == y[0] && slices.Equal(x[2:], y[2:])
}
