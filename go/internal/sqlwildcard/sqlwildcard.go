// Package sqlwildcard finds wildcard select lists in SQL text: `SELECT *`,
// `RETURNING *`, `DISTINCT ON (...) *`, `alias.*`, `*` as an item of a list,
// and `TABLE name`, which stands for `SELECT * FROM name`.
//
// The PostgreSQL registries name the columns they read (see
// registry/postgres/store.Columns), and their tests use Find to refuse a
// wildcard, in the source and in the statements the suite runs. A statement
// with a wildcard returns whatever columns the table has, so a migration that
// adds or drops a column changes its result, and a connection that prepared
// it before the migration fails its next execution.
//
// The scan is lexical. It skips string literals, quoted identifiers,
// dollar-quoted strings and comments, and it allows a `*` that is not a list
// item: `count(*)` and multiplication. It does not parse SQL, so it also
// accepts a fragment of a statement, such as one string literal of the code
// that builds it. It errs toward reporting: `count(t.*)`, `to_jsonb(t.*)` and
// any text that starts with `*` are reported too, so write those another way.
package sqlwildcard

import (
	"strings"
)

// Wildcard is one wildcard Find reports.
type Wildcard struct {
	// Offset is the byte offset of the `*` in the text, or of the TABLE
	// keyword of a TABLE query.
	Offset int
	// Text is the `*` with the token that makes it a wildcard, such as
	// "SELECT *", "RETURNING *", "DISTINCT ON (...) *", ", *" or "f.*". A `*`
	// at the start of the text is reported as "*", and a TABLE query as
	// "TABLE".
	Text string
}

// keywordsBeforeList are the keywords a select list follows. A `*` right after
// one of them is the whole list.
var keywordsBeforeList = map[string]bool{
	"SELECT":    true,
	"RETURNING": true,
	"DISTINCT":  true,
	"ALL":       true,
}

type tokenKind int

const (
	tokenWord   tokenKind = iota // identifier, keyword or quoted identifier
	tokenNumber                  // numeric literal or $N placeholder
	tokenString                  // string literal of any quoting
	tokenPunct                   // any other single character
)

type token struct {
	kind  tokenKind
	text  string
	start int
}

// Find returns the wildcard select lists in sql, in the order they appear.
func Find(sql string) []Wildcard {
	tokens := tokenize(sql)

	var found []Wildcard
	for i, tok := range tokens {
		switch {
		case tok.kind == tokenPunct && tok.text == "*":
			if text, ok := wildcardText(tokens, i); ok {
				found = append(found, Wildcard{Offset: tok.start, Text: text})
			}
		case isTableQuery(tokens, i):
			found = append(found, Wildcard{Offset: tok.start, Text: "TABLE"})
		}
	}
	return found
}

// queryStarters are the tokens after which a query can begin: a TABLE there is
// a TABLE query, not part of CREATE TABLE, LOCK TABLE and the like.
var queryStarters = map[string]bool{
	";":         true,
	"(":         true,
	"UNION":     true,
	"INTERSECT": true,
	"EXCEPT":    true,
	"ALL":       true,
	"DISTINCT":  true,
}

// isTableQuery reports whether tokens[i] is the TABLE keyword of a TABLE
// query: unquoted, where a query begins, and followed by a name. TABLE is a
// reserved word, so an unquoted one is always the keyword.
func isTableQuery(tokens []token, i int) bool {
	tok := tokens[i]
	if tok.kind != tokenWord || !strings.EqualFold(tok.text, "TABLE") {
		return false
	}
	if i+1 >= len(tokens) || tokens[i+1].kind != tokenWord {
		return false
	}
	if i == 0 {
		return true
	}
	prev := tokens[i-1]
	if prev.kind == tokenWord && isQuoted(prev.text) {
		return false
	}
	return queryStarters[strings.ToUpper(prev.text)]
}

// wildcardText decides whether the `*` at tokens[i] is a wildcard, from the
// token before it.
func wildcardText(tokens []token, i int) (string, bool) {
	if i == 0 {
		return "*", true
	}
	prev := tokens[i-1]

	switch {
	case prev.kind == tokenPunct && prev.text == ".":
		// alias.*, "quoted".*, (composite).*
		if i >= 2 {
			return tokens[i-2].text + ".*", true
		}
		return ".*", true
	case prev.kind == tokenPunct && prev.text == ",":
		return ", *", true
	case prev.kind == tokenWord && keywordsBeforeList[strings.ToUpper(prev.text)] && !isQuoted(prev.text):
		return strings.ToUpper(prev.text) + " *", true
	case prev.kind == tokenPunct && prev.text == ")" && followsDistinctOn(tokens, i-1):
		return "DISTINCT ON (...) *", true
	default:
		// count(*), a * b, (a) * b, $1 * 2
		return "", false
	}
}

// followsDistinctOn reports whether the ")" at tokens[closing] closes the
// expression list of DISTINCT ON.
func followsDistinctOn(tokens []token, closing int) bool {
	depth := 0
	for j := closing; j >= 0; j-- {
		if tokens[j].kind != tokenPunct {
			continue
		}
		switch tokens[j].text {
		case ")":
			depth++
		case "(":
			depth--
			if depth == 0 {
				return j >= 2 && isKeyword(tokens[j-1], "ON") && isKeyword(tokens[j-2], "DISTINCT")
			}
		}
	}
	return false
}

func isKeyword(tok token, keyword string) bool {
	return tok.kind == tokenWord && strings.EqualFold(tok.text, keyword)
}

func isQuoted(word string) bool {
	return strings.HasPrefix(word, `"`)
}

// tokenize splits sql into tokens, dropping whitespace and comments.
func tokenize(sql string) []token {
	var tokens []token

	for i := 0; i < len(sql); {
		c := sql[i]

		switch {
		case isSpace(c):
			i++
			continue
		case c == '-' && strings.HasPrefix(sql[i:], "--"):
			i = skipLineComment(sql, i)
			continue
		case c == '/' && strings.HasPrefix(sql[i:], "/*"):
			i = skipBlockComment(sql, i)
			continue
		}

		start := i
		var kind tokenKind
		switch {
		case c == '\'':
			kind, i = tokenString, skipQuoted(sql, i, '\'')
		case (c == 'E' || c == 'e') && i+1 < len(sql) && sql[i+1] == '\'':
			kind, i = tokenString, skipEscapeString(sql, i+1)
		case c == '"':
			kind, i = tokenWord, skipQuoted(sql, i, '"')
		case c == '$':
			kind, i = scanDollar(sql, i)
		case isWordStart(c):
			kind, i = tokenWord, scanWord(sql, i)
		case isDigit(c):
			kind, i = tokenNumber, scanNumber(sql, i)
		default:
			kind, i = tokenPunct, i+1
		}

		tokens = append(tokens, token{kind: kind, text: sql[start:i], start: start})
	}

	return tokens
}

func skipLineComment(sql string, i int) int {
	end := strings.IndexByte(sql[i:], '\n')
	if end < 0 {
		return len(sql)
	}
	return i + end + 1
}

// skipBlockComment skips a /* */ comment, which nests in PostgreSQL.
func skipBlockComment(sql string, i int) int {
	depth := 0
	for i < len(sql) {
		switch {
		case strings.HasPrefix(sql[i:], "/*"):
			depth++
			i += 2
		case strings.HasPrefix(sql[i:], "*/"):
			depth--
			i += 2
			if depth == 0 {
				return i
			}
		default:
			i++
		}
	}
	return len(sql)
}

// skipQuoted skips a literal that starts with quote at sql[i], in which a
// doubled quote stands for one. An unterminated literal runs to the end of the
// text.
func skipQuoted(sql string, i int, quote byte) int {
	for i++; i < len(sql); i++ {
		if sql[i] != quote {
			continue
		}
		if i+1 < len(sql) && sql[i+1] == quote {
			i++
			continue
		}
		return i + 1
	}
	return len(sql)
}

// skipEscapeString skips an E'...' string whose opening quote is at sql[i]: a
// backslash escapes the next byte, and a doubled quote stands for one.
func skipEscapeString(sql string, i int) int {
	for i++; i < len(sql); i++ {
		switch sql[i] {
		case '\\':
			i++
		case '\'':
			if i+1 < len(sql) && sql[i+1] == '\'' {
				i++
				continue
			}
			return i + 1
		}
	}
	return len(sql)
}

// scanDollar reads a $N placeholder or a dollar-quoted string, $tag$...$tag$.
// A $ that starts neither is a punctuation token.
func scanDollar(sql string, i int) (tokenKind, int) {
	if i+1 < len(sql) && isDigit(sql[i+1]) {
		return tokenNumber, scanNumber(sql, i+1)
	}

	j := i + 1
	if j < len(sql) && isWordStart(sql[j]) {
		j = scanTag(sql, j)
	}
	if j >= len(sql) || sql[j] != '$' {
		return tokenPunct, i + 1
	}

	delimiter := sql[i : j+1]
	end := strings.Index(sql[j+1:], delimiter)
	if end < 0 {
		return tokenString, len(sql)
	}
	return tokenString, j + 1 + end + len(delimiter)
}

func scanTag(sql string, i int) int {
	for i < len(sql) && (isWordStart(sql[i]) || isDigit(sql[i])) {
		i++
	}
	return i
}

func scanWord(sql string, i int) int {
	for i < len(sql) && (isWordStart(sql[i]) || isDigit(sql[i]) || sql[i] == '$') {
		i++
	}
	return i
}

func scanNumber(sql string, i int) int {
	for i < len(sql) && (isDigit(sql[i]) || sql[i] == '.' && i+1 < len(sql) && isDigit(sql[i+1])) {
		i++
	}
	return i
}

func isSpace(c byte) bool {
	return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' || c == '\v'
}

func isWordStart(c byte) bool {
	return c == '_' || c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= 0x80
}

func isDigit(c byte) bool {
	return c >= '0' && c <= '9'
}
