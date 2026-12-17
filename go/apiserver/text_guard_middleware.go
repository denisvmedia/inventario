package apiserver

import (
	"bytes"
	"io"
	"log/slog"
	"mime"
	"net/http"
	"net/url"
	"strings"
	"unicode/utf8"

	"github.com/go-chi/render"
	"github.com/go-extras/errx"

	"go.5x5.cz/inventario/internal/errormarshal"
	"go.5x5.cz/inventario/jsonapi"
)

var (
	// ErrNULCharacter is the error for a request that carries a NUL character.
	ErrNULCharacter = errx.NewSentinel("the request contains a NUL character, which text cannot hold")
	// ErrInvalidUTF8 is the error for a request whose path or query is not
	// UTF-8 text once decoded.
	ErrInvalidUTF8 = errx.NewSentinel("the request contains bytes that are not UTF-8 text")
)

// textRefusal is why RejectUnstorableText refuses a request: the error and
// the JSON:API code it answers with.
type textRefusal struct {
	err  error
	code string
}

var (
	nulCharacterRefusal = &textRefusal{err: ErrNULCharacter, code: "request.nul_character"}
	invalidUTF8Refusal  = &textRefusal{err: ErrInvalidUTF8, code: "request.invalid_utf8"}
)

// nulScanMaxBodyBytes is the largest body RejectUnstorableText scans. It is
// the cap ValidateNoUserProvidedTenantID refuses larger bodies at, so behind
// that middleware every body it scans is already in memory; a larger body
// passes through unscanned rather than being refused twice.
const nulScanMaxBodyBytes = tenantScanMaxBodyBytes

// intakeDeliveryPath reports whether path is POST /g/{groupSlug}/intake, the
// delivery endpoint for documents from other systems. It checks each field
// for a NUL itself and answers with a 422 that names the field, which its
// user documentation promises, so RejectUnstorableText leaves its body alone.
func intakeDeliveryPath(path string) bool {
	rest, ok := strings.CutPrefix(path, "/api/v1/g/")
	if !ok {
		return false
	}
	slug, tail, _ := strings.Cut(rest, "/")
	return slug != "" && tail == "intake"
}

// RejectUnstorableText answers 400 Bad Request to a request that carries text
// PostgreSQL cannot store, before any handler reads it:
//   - a NUL character (U+0000) in the path, the query string or the body,
//     with the JSON:API code "request.nul_character";
//   - a decoded path, query key or query value that is not valid UTF-8, such
//     as /commodities/%FF, with the code "request.invalid_utf8".
//
// The error's meta names the part of the request: "path", "query" or "body".
//
// PostgreSQL cannot store NUL in text or in JSONB and refuses bytes that are
// not UTF-8, so without this guard such a string in anything a handler
// writes (an item name, a tag, a note, a user's name) or looks up (an id in
// the path, a filter in the query) fails at the database and answers 500.
// No field has a use for either, so one guard here replaces a check in every
// model.
//
// What it scans:
//   - the decoded path;
//   - the raw query string for "%00", the only way a NUL can appear in it (Go
//     refuses a request line with a raw control character), and each decoded
//     key and value for valid UTF-8;
//   - the body of a POST, PUT, PATCH or DELETE that is not multipart, up to
//     nulScanMaxBodyBytes, for a raw NUL byte, a JSON escape \u0000 whose
//     backslash is not itself escaped, and "%00" in a form-encoded body.
//
// A body is not checked for UTF-8: encoding/json turns bytes that are not
// UTF-8 into U+FFFD when it decodes a string, and the only handler that reads
// a form-encoded body, the intake delivery, checks its fields itself.
// Multipart bodies carry file bytes and are not scanned; a handler that reads
// text fields from one checks them itself. The body of the intake delivery
// endpoint is not scanned either (see intakeDeliveryPath).
func RejectUnstorableText() func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			refusal, part, err := findUnstorableText(r)
			if err != nil {
				slog.WarnContext(r.Context(), "Failed to read the request body for the text check", "error", err)
				badRequest(w, r, err)
				return
			}
			if refusal == nil {
				next.ServeHTTP(w, r)
				return
			}
			slog.InfoContext(r.Context(), "Request refused: it contains text the database cannot store",
				"method", r.Method, "path", r.URL.EscapedPath(), "part", part, "code", refusal.code)
			render.Render(w, r, jsonapi.NewErrors(jsonapi.Error{
				Err:            refusal.err,
				UserError:      errormarshal.Marshal(refusal.err),
				HTTPStatusCode: http.StatusBadRequest,
				StatusText:     "Bad Request",
				Code:           refusal.code,
				Meta:           map[string]any{"part": part},
			}))
		})
	}
}

// findUnstorableText returns why RejectUnstorableText refuses r and the part
// of the request at fault, or a nil refusal when r passes.
func findUnstorableText(r *http.Request) (*textRefusal, string, error) {
	switch {
	case strings.ContainsRune(r.URL.Path, 0):
		return nulCharacterRefusal, "path", nil
	case !utf8.ValidString(r.URL.Path):
		return invalidUTF8Refusal, "path", nil
	case strings.Contains(r.URL.RawQuery, "%00"):
		return nulCharacterRefusal, "query", nil
	case !queryIsUTF8(r.URL.RawQuery):
		return invalidUTF8Refusal, "query", nil
	}
	found, err := bodyHasNUL(r)
	if err != nil || !found {
		return nil, "", err
	}
	return nulCharacterRefusal, "body", nil
}

// queryIsUTF8 reports whether every key and value of rawQuery is valid UTF-8
// once decoded. A pair with a malformed escape is skipped, as r.URL.Query()
// skips it, since no handler sees it.
func queryIsUTF8(rawQuery string) bool {
	values, _ := url.ParseQuery(rawQuery)
	for key, list := range values {
		if !utf8.ValidString(key) {
			return false
		}
		for _, value := range list {
			if !utf8.ValidString(value) {
				return false
			}
		}
	}
	return true
}

// bodyHasNUL reads the body of a request RejectUnstorableText scans, restores
// it for the handler, and reports whether it carries a NUL.
func bodyHasNUL(r *http.Request) (bool, error) {
	switch r.Method {
	case http.MethodPost, http.MethodPut, http.MethodPatch, http.MethodDelete:
		// These carry a body the handler reads.
	default:
		return false, nil
	}
	if r.Body == nil || r.Body == http.NoBody {
		return false, nil
	}
	contentType := r.Header.Get("Content-Type")
	if strings.HasPrefix(strings.ToLower(contentType), "multipart/") || intakeDeliveryPath(r.URL.Path) {
		return false, nil
	}

	body, err := io.ReadAll(io.LimitReader(r.Body, nulScanMaxBodyBytes+1))
	if err != nil {
		return false, err
	}
	if int64(len(body)) > nulScanMaxBodyBytes {
		// Too large to scan: hand the handler the bytes read so far followed
		// by the rest of the stream.
		r.Body = readCloser{Reader: io.MultiReader(bytes.NewReader(body), r.Body), Closer: r.Body}
		return false, nil
	}
	_ = r.Body.Close()
	r.Body = io.NopCloser(bytes.NewReader(body))

	if bytes.IndexByte(body, 0) >= 0 || hasJSONNULEscape(body) {
		return true, nil
	}
	mediaType, _, _ := mime.ParseMediaType(contentType)
	return mediaType == "application/x-www-form-urlencoded" && bytes.Contains(body, []byte("%00")), nil
}

// readCloser joins a Reader with the Closer of the stream it reads from.
type readCloser struct {
	io.Reader
	io.Closer
}

// hasJSONNULEscape reports whether body holds the JSON escape \u0000 with a
// backslash that is not itself escaped: in `"\\u0000"` the two backslashes are
// one literal backslash followed by the text u0000, while `"\\\u0000"` is a
// backslash followed by a NUL. JSON allows only a lower-case u in the escape.
func hasJSONNULEscape(body []byte) bool {
	escape := []byte(`u0000`)
	offset := 0
	for {
		j := bytes.Index(body[offset:], escape)
		if j < 0 {
			return false
		}
		at := offset + j
		backslashes := 0
		for k := at - 1; k >= 0 && body[k] == '\\'; k-- {
			backslashes++
		}
		if backslashes%2 == 1 {
			return true
		}
		offset = at + len(escape)
	}
}
