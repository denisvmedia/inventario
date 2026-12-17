package shared

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"reflect"
	"strings"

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
		return []error{fmt.Errorf("config file: %w", err)}
	}

	var doc yaml.Node
	if err := yaml.Unmarshal(data, &doc); err != nil {
		return []error{fmt.Errorf("config file %s: %w", path, err)}
	}
	if len(doc.Content) == 0 || isNull(doc.Content[0]) {
		return nil
	}
	root := doc.Content[0]
	if root.Kind != yaml.MappingNode {
		return []error{fmt.Errorf("config file %s: line %d: the file must be a mapping of keys to values", path, root.Line)}
	}

	errs := checkKeys(path, "", root)
	node := root
	keyPrefix := ""
	if fileKey != "" {
		errs = append(errs, checkNestedSection(path, root, fileKey)...)
		node = mappingValue(root, fileKey)
		keyPrefix = fileKey + "."
	}
	if node == nil || isNull(node) {
		return errs
	}
	if node.Kind != yaml.MappingNode {
		if err := decodeNode(node, section); err != nil {
			errs = append(errs, fmt.Errorf("config file %s: %s: %w", path, fileKey, err))
		}
		return errs
	}
	if node != root {
		errs = append(errs, checkKeys(path, keyPrefix, node)...)
	}

	// Merge keys ("<<: *base") first, so a key written next to one wins over
	// the merged value wherever it stands, as in a decode of the whole
	// mapping.
	for _, merges := range []bool{true, false} {
		for i := 0; i+1 < len(node.Content); i += 2 {
			if isMergeKey(node.Content[i]) != merges {
				continue
			}
			pair := &yaml.Node{Kind: yaml.MappingNode, Tag: "!!map", Content: node.Content[i : i+2]}
			if err := decodeNode(pair, section); err != nil {
				errs = append(errs, fmt.Errorf("config file %s: %s%s: %w", path, keyPrefix, node.Content[i].Value, err))
			}
		}
	}
	return errs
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

// checkKeys reports each key of the mapping m written more than once. The
// YAML decoder refuses such a mapping as a whole, and the reader decodes one
// key at a time, so it checks for them itself.
func checkKeys(path, keyPrefix string, m *yaml.Node) []error {
	var errs []error
	seen := make(map[string]int)
	for i := 0; i+1 < len(m.Content); i += 2 {
		key := m.Content[i]
		if isMergeKey(key) {
			continue
		}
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

// mappingValue returns the value of key in the mapping m, the last one when
// the key is written more than once, or nil.
func mappingValue(m *yaml.Node, key string) *yaml.Node {
	var value *yaml.Node
	for i := 0; i+1 < len(m.Content); i += 2 {
		if m.Content[i].Value == key {
			value = m.Content[i+1]
		}
	}
	return value
}

func isNull(n *yaml.Node) bool {
	return n.Kind == yaml.ScalarNode && n.Tag == "!!null"
}
