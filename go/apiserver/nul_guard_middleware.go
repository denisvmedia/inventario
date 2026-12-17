package apiserver

import (
	"bytes"
	"io"
	"log/slog"
	"mime"
	"net/http"
	"strings"

	"github.com/go-chi/render"
	"github.com/go-extras/errx"

	"go.5x5.cz/inventario/internal/errormarshal"
	"go.5x5.cz/inventario/jsonapi"
)

// ErrNULCharacter is the error for a request that carries a NUL character.
var ErrNULCharacter = errx.NewSentinel("the request contains a NUL character, which text cannot hold")

// nulCharacterCode is the JSON:API error code RejectNULCharacters answers with.
const nulCharacterCode = "request.nul_character"

// nulScanMaxBodyBytes is the largest body RejectNULCharacters scans. It is
// the cap ValidateNoUserProvidedTenantID refuses larger bodies at, so behind
// that middleware every body it scans is already in memory; a larger body
// passes through unscanned rather than being refused twice.
const nulScanMaxBodyBytes = tenantScanMaxBodyBytes

// intakeDeliveryPath reports whether path is POST /g/{groupSlug}/intake, the
// delivery endpoint for documents from other systems. It checks each field
// for a NUL itself and answers with a 422 that names the field, which its
// user documentation promises, so RejectNULCharacters leaves its body alone.
func intakeDeliveryPath(path string) bool {
	rest, ok := strings.CutPrefix(path, "/api/v1/g/")
	if !ok {
		return false
	}
	slug, tail, _ := strings.Cut(rest, "/")
	return slug != "" && tail == "intake"
}

// RejectNULCharacters answers 400 Bad Request with the JSON:API code
// "request.nul_character" to a request that carries a NUL character (U+0000)
// in its path, its query string or its body, before any handler reads it.
//
// PostgreSQL cannot store NUL in text or in JSONB, so without this guard a
// NUL in any string a handler writes (an item name, a tag, a note, a user's
// name) or looks up (an id in the path) fails at the database and answers
// 500. No field has a use for NUL, so one guard here replaces a check in
// every model.
//
// What it scans:
//   - the decoded path, and the raw query string for "%00", the only way a
//     NUL can appear in it (Go refuses a request line with a raw control
//     character);
//   - the body of a POST, PUT, PATCH or DELETE that is not multipart, up to
//     nulScanMaxBodyBytes, for a raw NUL byte, a JSON escape \u0000 whose
//     backslash is not itself escaped, and "%00" in a form-encoded body.
//
// Multipart bodies carry file bytes and are not scanned; a handler that reads
// text fields from one checks them itself. The body of the intake delivery
// endpoint is not scanned either (see intakeDeliveryPath).
func RejectNULCharacters() func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			part := ""
			switch {
			case strings.ContainsRune(r.URL.Path, 0):
				part = "path"
			case strings.Contains(r.URL.RawQuery, "%00"):
				part = "query"
			default:
				found, err := bodyHasNUL(r)
				if err != nil {
					slog.WarnContext(r.Context(), "Failed to read the request body for the NUL check", "error", err)
					badRequest(w, r, err)
					return
				}
				if found {
					part = "body"
				}
			}
			if part == "" {
				next.ServeHTTP(w, r)
				return
			}
			slog.InfoContext(r.Context(), "Request refused: it contains a NUL character",
				"method", r.Method, "path", r.URL.EscapedPath(), "part", part)
			render.Render(w, r, jsonapi.NewErrors(jsonapi.Error{
				Err:            ErrNULCharacter,
				UserError:      errormarshal.Marshal(ErrNULCharacter),
				HTTPStatusCode: http.StatusBadRequest,
				StatusText:     "Bad Request",
				Code:           nulCharacterCode,
				Meta:           map[string]any{"part": part},
			}))
		})
	}
}

// bodyHasNUL reads the body of a request RejectNULCharacters scans, restores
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
