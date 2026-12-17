package shared

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"reflect"
	"slices"
	"strings"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"gopkg.in/yaml.v3"
)

// readConfigFile decodes the section at the top-level key fileKey of the
// YAML file at path into section, which is a struct that holds the defaults
// already; an empty fileKey reads the top level itself. Each key is decoded
// on its own, so a value that cannot be parsed is reported with its key and
// the other keys still apply. A missing file is not an error.
func readConfigFile(path, fileKey string, section reflect.Value) []error {
	data, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if err != nil {
		return []error{errxtrace.Wrap("config file", err)}
	}

	var doc yaml.Node
	if err := yaml.Unmarshal(data, &doc); err != nil {
		return []error{errxtrace.Wrap("config file "+path, err)}
	}
	if len(doc.Content) == 0 || isNull(doc.Content[0]) {
		return nil
	}
	root := doc.Content[0]
	if root.Kind != yaml.MappingNode {
		return []error{fmt.Errorf("config file %s: line %d: the file must be a mapping of keys to values", path, root.Line)}
	}

	errs := checkAllKeys(path, "", root)
	merges := newMergeResolver()
	node := root
	keyPrefix := ""
	if fileKey != "" {
		errs = append(errs, checkNestedSection(path, root, fileKey)...)
		node = merges.value(root, fileKey)
		keyPrefix = fileKey + "."
	}
	if node == nil || isNull(node) {
		return errs
	}
	if node.Kind != yaml.MappingNode {
		if err := decodeNode(node, section); err != nil {
			errs = append(errs, errxtrace.Wrap(fmt.Sprintf("config file %s: %s", path, fileKey), err))
		}
		return errs
	}

	merged := merges.resolve(node)
	for _, key := range merged.cycles {
		errs = append(errs, fmt.Errorf("config file %s: %s%s: line %d: the merge brings in a mapping it is part of", path, keyPrefix, key.Value, key.Line))
	}
	for _, pair := range append(merged.badMerges, merged.pairs...) {
		if err := decodeNode(&yaml.Node{Kind: yaml.MappingNode, Tag: "!!map", Content: pair[:]}, section); err != nil {
			errs = append(errs, errxtrace.Wrap(fmt.Sprintf("config file %s: %s%s", path, keyPrefix, pair[0].Value), err))
		}
	}
	return errs
}

// mergeResolver resolves the merge keys ("<<: *base") of the mappings of one
// document. It resolves each mapping once, however many times it is merged,
// and stops at a merge that brings in a mapping it is part of.
type mergeResolver struct {
	active map[*yaml.Node]bool
	done   map[*yaml.Node]*mergedMapping
}

// mergedMapping is a mapping with its merge keys resolved.
type mergedMapping struct {
	// pairs are the key and value pairs that apply, merged ones first.
	pairs [][2]*yaml.Node
	// badMerges are the merge keys whose value is not a mapping or a list of
	// mappings; decoding one reports that.
	badMerges [][2]*yaml.Node
	// cycles are the merge keys that bring in a mapping they are part of.
	cycles []*yaml.Node
}

func newMergeResolver() *mergeResolver {
	return &mergeResolver{active: map[*yaml.Node]bool{}, done: map[*yaml.Node]*mergedMapping{}}
}

// resolve resolves the merge keys of the mapping m as a decode of the whole
// mapping does: a key written in m wins over a merged one, and of the merged
// sources the first that has a key gives its value. A value that a key of m
// replaces is left out, so it is never parsed.
func (r *mergeResolver) resolve(m *yaml.Node) *mergedMapping {
	if res, ok := r.done[m]; ok {
		return res
	}
	r.active[m] = true
	defer delete(r.active, m)

	res := &mergedMapping{}
	written := make(map[string]bool)
	var explicit [][2]*yaml.Node
	for i := 0; i+1 < len(m.Content); i += 2 {
		if !isMergeKey(m.Content[i]) {
			explicit = append(explicit, [2]*yaml.Node{m.Content[i], m.Content[i+1]})
			written[m.Content[i].Value] = true
		}
	}
	for i := 0; i+1 < len(m.Content); i += 2 {
		if isMergeKey(m.Content[i]) {
			r.merge(res, written, m.Content[i], m.Content[i+1])
		}
	}
	res.pairs = append(res.pairs, explicit...)
	r.done[m] = res
	return res
}

// merge adds to res what the merge key key with the value value brings in,
// skipping the keys in written and adding the ones it adds to written.
func (r *mergeResolver) merge(res *mergedMapping, written map[string]bool, key, value *yaml.Node) {
	sources, ok := mergeSources(value)
	if !ok {
		res.badMerges = appendNew(res.badMerges, [2]*yaml.Node{key, value})
		return
	}
	for _, source := range sources {
		if r.active[source] {
			res.cycles = appendNew(res.cycles, key)
			continue
		}
		sub := r.resolve(source)
		res.badMerges = appendNew(res.badMerges, sub.badMerges...)
		res.cycles = appendNew(res.cycles, sub.cycles...)
		for _, pair := range sub.pairs {
			if !written[pair[0].Value] {
				written[pair[0].Value] = true
				res.pairs = append(res.pairs, pair)
			}
		}
	}
}

// appendNew appends the elements of add that list does not hold yet.
func appendNew[T comparable](list []T, add ...T) []T {
	for _, v := range add {
		if !slices.Contains(list, v) {
			list = append(list, v)
		}
	}
	return list
}

// value returns the value of key in the mapping m, the last one when the key
// is written more than once, or the merged one when m brings the key in
// through a merge key only, or nil.
func (r *mergeResolver) value(m *yaml.Node, key string) *yaml.Node {
	var value *yaml.Node
	for _, pair := range r.resolve(m).pairs {
		if pair[0].Value == key {
			value = resolveAlias(pair[1])
		}
	}
	return value
}

// mergeSources returns the mappings the value of a merge key brings in: the
// mapping itself, or each mapping of a list. ok is false for any other value.
func mergeSources(value *yaml.Node) (sources []*yaml.Node, ok bool) {
	value = resolveAlias(value)
	switch value.Kind {
	case yaml.MappingNode:
		return []*yaml.Node{value}, true
	case yaml.SequenceNode:
		for _, item := range value.Content {
			item = resolveAlias(item)
			if item.Kind != yaml.MappingNode {
				return nil, false
			}
			sources = append(sources, item)
		}
		return sources, true
	default:
		return nil, false
	}
}

func resolveAlias(n *yaml.Node) *yaml.Node {
	for n.Kind == yaml.AliasNode && n.Alias != nil {
		n = n.Alias
	}
	return n
}

func isMergeKey(n *yaml.Node) bool {
	return n.Kind == yaml.ScalarNode && n.Tag == "!!merge"
}

// decodeNode decodes node into the struct section, leaving the fields it does
// not name as they are. A type error comes back as its lines alone.
func decodeNode(node *yaml.Node, section reflect.Value) error {
	err := node.Decode(section.Addr().Interface())
	if typeErr, ok := errors.AsType[*yaml.TypeError](err); ok {
		return errors.New(strings.Join(typeErr.Errors, "; "))
	}
	return err
}

// checkAllKeys runs checkKeys on every mapping of the document below the node
// n, merge sources included, without following aliases, which point back
// into the same document.
func checkAllKeys(path, keyPrefix string, n *yaml.Node) []error {
	var errs []error
	switch n.Kind {
	case yaml.MappingNode:
		errs = checkKeys(path, keyPrefix, n)
		for i := 0; i+1 < len(n.Content); i += 2 {
			errs = append(errs, checkAllKeys(path, keyPrefix+n.Content[i].Value+".", n.Content[i+1])...)
		}
	case yaml.SequenceNode:
		for i, item := range n.Content {
			errs = append(errs, checkAllKeys(path, fmt.Sprintf("%s[%d].", strings.TrimSuffix(keyPrefix, "."), i), item)...)
		}
	}
	return errs
}

// checkKeys reports each key of the mapping m written more than once. The
// YAML decoder refuses such a mapping as a whole, and the reader decodes one
// key at a time, so it checks for them itself.
func checkKeys(path, keyPrefix string, m *yaml.Node) []error {
	var errs []error
	seen := make(map[string]int)
	for i := 0; i+1 < len(m.Content); i += 2 {
		key := m.Content[i]
		if line, ok := seen[key.Value]; ok {
			errs = append(errs, fmt.Errorf("config file %s: %s%s: line %d: the key is already set at line %d", path, keyPrefix, key.Value, key.Line, line))
			continue
		}
		seen[key.Value] = key.Line
	}
	return errs
}

// checkNestedSection reports the section fileKey ("backoffice.bootstrap")
// written as nested keys ("backoffice:" with "bootstrap:" under it), which
// the reader would otherwise ignore without a word.
func checkNestedSection(path string, root *yaml.Node, fileKey string) []error {
	var errs []error
	for i := 0; i+1 < len(root.Content); i += 2 {
		key := root.Content[i]
		rest, ok := strings.CutPrefix(fileKey, key.Value+".")
		if !ok || findDottedKey(root.Content[i+1], rest) == nil {
			continue
		}
		errs = append(errs, fmt.Errorf(
			"config file %s: line %d: the %s section is written as keys nested under %q, which are not read; write it as one top-level key, %q",
			path, key.Line, fileKey, key.Value+":", fileKey+":"))
	}
	return errs
}

// findDottedKey returns the key node that ends the dotted key in the mapping
// m, written as one key or as nested mappings, or nil.
func findDottedKey(m *yaml.Node, key string) *yaml.Node {
	if m.Kind != yaml.MappingNode {
		return nil
	}
	for i := 0; i+1 < len(m.Content); i += 2 {
		k := m.Content[i]
		if k.Value == key {
			return k
		}
		if rest, ok := strings.CutPrefix(key, k.Value+"."); ok {
			if found := findDottedKey(m.Content[i+1], rest); found != nil {
				return found
			}
		}
	}
	return nil
}

func isNull(n *yaml.Node) bool {
	return n.Kind == yaml.ScalarNode && n.Tag == "!!null"
}
