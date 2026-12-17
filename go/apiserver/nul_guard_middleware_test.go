package apiserver_test

import (
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/internal/checkers"
)

type nulGuardRequest struct {
	name        string
	method      string
	target      string
	contentType string
	body        string
}

// serveThroughNULGuard sends req through RejectNULCharacters and returns the
// response and the body the handler behind it read, or ok=false when the
// handler did not run.
func serveThroughNULGuard(c *qt.C, req nulGuardRequest) (rr *httptest.ResponseRecorder, handlerBody string, ok bool) {
	c.Helper()
	next := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, err := io.ReadAll(r.Body)
		c.Assert(err, qt.IsNil)
		handlerBody, ok = string(b), true
		w.WriteHeader(http.StatusNoContent)
	})
	var body io.Reader
	if req.body != "" {
		body = strings.NewReader(req.body)
	}
	r := httptest.NewRequest(req.method, req.target, body)
	if req.contentType != "" {
		r.Header.Set("Content-Type", req.contentType)
	}
	rr = httptest.NewRecorder()
	apiserver.RejectNULCharacters()(next).ServeHTTP(rr, r)
	return rr, handlerBody, ok
}

func TestRejectNULCharacters_RefusesNUL(t *testing.T) {
	for _, tc := range []struct {
		nulGuardRequest
		part string
	}{
		{nulGuardRequest{name: "in the path", method: http.MethodGet, target: "/api/v1/g/a%00b/commodities"}, "path"},
		{nulGuardRequest{name: "in a query value", method: http.MethodGet, target: "/api/v1/g/home/commodities?q=a%00b"}, "query"},
		{nulGuardRequest{name: "in a query key", method: http.MethodGet, target: "/api/v1/g/home/commodities?a%00=b"}, "query"},
		{nulGuardRequest{name: "as a JSON escape", method: http.MethodPost, target: "/api/v1/register", contentType: "application/json", body: `{"name":"a\u0000b"}`}, "body"},
		{nulGuardRequest{name: "as a JSON escape after an escaped backslash", method: http.MethodPut, target: "/api/v1/auth/me", contentType: "application/json", body: `{"name":"\\\u0000"}`}, "body"},
		{nulGuardRequest{name: "as a JSON escape in a key", method: http.MethodPatch, target: "/api/v1/g/home/commodities/1", contentType: "application/vnd.api+json", body: `{"\u0000":1}`}, "body"},
		{nulGuardRequest{name: "as a JSON escape without a content type", method: http.MethodPost, target: "/api/v1/auth/login", body: `{"email":"\u0000"}`}, "body"},
		{nulGuardRequest{name: "in the body of a DELETE", method: http.MethodDelete, target: "/api/v1/groups/g1/collection-set", contentType: "application/json", body: `{"ids":["\u0000"]}`}, "body"},
		{nulGuardRequest{name: "as a raw byte", method: http.MethodPost, target: "/api/v1/auth/login", contentType: "text/plain", body: "a\x00b"}, "body"},
		{nulGuardRequest{name: "in a form-encoded body", method: http.MethodPost, target: "/api/v1/g/home/locations", contentType: "application/x-www-form-urlencoded; charset=utf-8", body: "name=a%00b"}, "body"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			rr, _, ran := serveThroughNULGuard(c, tc.nulGuardRequest)

			c.Assert(ran, qt.IsFalse, qt.Commentf("the handler ran"))
			c.Assert(rr.Code, qt.Equals, http.StatusBadRequest)
			c.Assert(rr.Body.Bytes(), checkers.JSONPathEquals("$.errors[0].code"), "request.nul_character")
			c.Assert(rr.Body.Bytes(), checkers.JSONPathEquals("$.errors[0].meta.part"), tc.part)
		})
	}
}

func TestRejectNULCharacters_PassesTextWithoutNUL(t *testing.T) {
	for _, tc := range []nulGuardRequest{
		{name: "an escaped backslash before u0000", method: http.MethodPost, target: "/api/v1/register", contentType: "application/json", body: `{"name":"a\\u0000b"}`},
		{name: "two escaped backslashes before u0000", method: http.MethodPost, target: "/api/v1/register", contentType: "application/json", body: `{"name":"\\\\u0000"}`},
		{name: "%00 in a JSON string", method: http.MethodPost, target: "/api/v1/g/home/tags", contentType: "application/json", body: `{"name":"100%00"}`},
		{name: "an encoded percent sign before 00 in the query", method: http.MethodGet, target: "/api/v1/g/home/commodities?q=100%2500"},
		{name: "a multipart body", method: http.MethodPost, target: "/api/v1/g/home/uploads", contentType: "multipart/form-data; boundary=x", body: "--x\r\n\r\n\\u0000\x00\r\n--x--\r\n"},
		{name: "the body of an intake delivery", method: http.MethodPost, target: "/api/v1/g/home/intake", contentType: "application/json", body: `{"title":"Inv\u0000oice"}`},
		{name: "the body of a GET", method: http.MethodGet, target: "/api/v1/g/home/commodities", contentType: "application/json", body: `{"q":"\u0000"}`},
		{name: "a body over the scan limit", method: http.MethodPost, target: "/api/v1/g/home/tags", contentType: "application/json", body: `{"name":"\u0000"}` + strings.Repeat(" ", 1<<20)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			rr, handlerBody, ran := serveThroughNULGuard(c, tc)

			c.Assert(ran, qt.IsTrue, qt.Commentf("refused: %s", rr.Body.String()))
			c.Assert(handlerBody, qt.Equals, tc.body)
		})
	}
}

// The intake delivery endpoint keeps its own check of each field; the path
// and the query of such a request are still checked.
func TestRejectNULCharacters_ChecksTheTargetOfAnIntakeDelivery(t *testing.T) {
	c := qt.New(t)
	rr, _, ran := serveThroughNULGuard(c, nulGuardRequest{
		method: http.MethodPost, target: "/api/v1/g/home/intake?x=%00", contentType: "application/json", body: `{"title":"Invoice"}`,
	})
	c.Assert(ran, qt.IsFalse)
	c.Assert(rr.Code, qt.Equals, http.StatusBadRequest)
}
