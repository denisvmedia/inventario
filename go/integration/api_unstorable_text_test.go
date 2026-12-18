package integration_test

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/internal/checkers"
	"go.5x5.cz/inventario/models"
)

// PostgreSQL cannot store a NUL in text or JSONB. Every request below used to
// reach the database with one and answer 500; the API now refuses each with
// 400 before a handler runs.
func TestAPI_NULCharactersAreRefusedBeforeTheDatabase(t *testing.T) {
	server, fs, user1, _, jwtSecret, cleanup := setupTestAPIServer(t)
	defer cleanup()
	c := qt.New(t)

	tenant := must.Must(fs.TenantRegistry.GetDefault(context.Background()))
	tenant.RegistrationMode = models.RegistrationModeOpen
	must.Must(fs.TenantRegistry.Update(context.Background(), *tenant))

	areaID := seedAPILocationArea(c, fs, user1)
	token := must.Must(generateJWTToken(user1.user, jwtSecret))
	group := server.URL + "/api/v1/g/" + user1.group.Slug
	commodity := func(attributes string) string {
		return `{"data":{"type":"commodities","attributes":{` + attributes + `,"short_name":"Drill","area_id":"` + areaID +
			`","type":"electronics","count":1,"status":"in_use","draft":true,"original_price_currency":"USD"}}}`
	}

	for _, tc := range []struct {
		name   string
		method string
		url    string
		body   string
		token  string
	}{
		{name: "item name", method: http.MethodPost, url: group + "/commodities", body: commodity(`"name":"Dr\u0000ill"`), token: token},
		{name: "item tag", method: http.MethodPost, url: group + "/commodities", body: commodity(`"name":"Drill","tags":["t\u0000"]`), token: token},
		{name: "item notes", method: http.MethodPost, url: group + "/commodities", body: commodity(`"name":"Drill","comments":"c\u0000"`), token: token},
		{name: "location name", method: http.MethodPost, url: group + "/locations", body: `{"data":{"type":"locations","attributes":{"name":"L\u0000","address":"x"}}}`, token: token},
		{name: "group name", method: http.MethodPost, url: server.URL + "/api/v1/groups", body: `{"data":{"type":"groups","attributes":{"name":"G\u0000","group_currency":"USD"}}}`, token: token},
		{name: "profile name", method: http.MethodPut, url: server.URL + "/api/v1/auth/me", body: `{"name":"P\u0000"}`, token: token},
		{name: "item id in the path", method: http.MethodGet, url: group + "/commodities/a%00b", token: token},
		{name: "group slug in the path", method: http.MethodGet, url: server.URL + "/api/v1/g/a%00b/commodities", token: token},
		{name: "sign-up name for a new email", method: http.MethodPost, url: server.URL + "/api/v1/register", body: `{"email":"nul-new@example.com","password":"Lantern-Pebble-42","name":"N\u0000"}`},
		{name: "sign-up name for a known email", method: http.MethodPost, url: server.URL + "/api/v1/register", body: `{"email":"` + user1.user.Email + `","password":"Lantern-Pebble-42","name":"N\u0000"}`},
	} {
		c.Run(tc.name, func(c *qt.C) {
			status, body := doTextRequest(c, tc.method, tc.url, tc.body, tc.token)
			c.Assert(status, qt.Equals, http.StatusBadRequest, qt.Commentf("body=%s", body))
			c.Assert(body, checkers.JSONPathEquals("$.errors[0].code"), "request.nul_character")
		})
	}

	// The text \u0000, a backslash followed by u0000, is no NUL and is stored
	// as it was sent.
	status, body := doTextRequest(c, http.MethodPost, group+"/locations",
		`{"data":{"type":"locations","attributes":{"name":"a\\u0000b","address":"x"}}}`, token)
	c.Assert(status, qt.Equals, http.StatusCreated, qt.Commentf("body=%s", body))
	var created struct {
		Data struct {
			Attributes struct {
				Name string `json:"name"`
			} `json:"attributes"`
		} `json:"data"`
	}
	c.Assert(json.Unmarshal(body, &created), qt.IsNil)
	c.Assert(created.Data.Attributes.Name, qt.Equals, `a\u0000b`)
}

// PostgreSQL refuses text that is not UTF-8. A path or query value that
// decodes to such bytes used to reach the database and answer 500; the API
// now refuses it with 400 before a handler runs. A JSON body needs no such
// check: encoding/json decodes the bytes to U+FFFD.
func TestAPI_InvalidUTF8IsRefusedBeforeTheDatabase(t *testing.T) {
	server, _, user1, _, jwtSecret, cleanup := setupTestAPIServer(t)
	defer cleanup()
	c := qt.New(t)

	token := must.Must(generateJWTToken(user1.user, jwtSecret))
	group := server.URL + "/api/v1/g/" + user1.group.Slug

	for _, tc := range []struct {
		name string
		url  string
		part string
	}{
		{name: "item id in the path", url: group + "/commodities/%FF", part: "path"},
		{name: "location id in the path", url: group + "/locations/a%C0%80", part: "path"},
		{name: "group slug in the path", url: server.URL + "/api/v1/g/%FF/commodities", part: "path"},
		{name: "brand search", url: group + "/commodities/brands?q=%FF", part: "query"},
		{name: "tag search", url: group + "/tags/autocomplete?kind=commodity&q=a%FEb", part: "query"},
	} {
		c.Run(tc.name, func(c *qt.C) {
			status, body := doTextRequest(c, http.MethodGet, tc.url, "", token)
			c.Assert(status, qt.Equals, http.StatusBadRequest, qt.Commentf("body=%s", body))
			c.Assert(body, checkers.JSONPathEquals("$.errors[0].code"), "request.invalid_utf8")
			c.Assert(body, checkers.JSONPathEquals("$.errors[0].meta.part"), tc.part)
		})
	}

	status, body := doTextRequest(c, http.MethodPost, group+"/locations",
		"{\"data\":{\"type\":\"locations\",\"attributes\":{\"name\":\"a\xffb\",\"address\":\"x\"}}}", token)
	c.Assert(status, qt.Equals, http.StatusCreated, qt.Commentf("body=%s", body))
	c.Assert(body, checkers.JSONPathEquals("$.data.attributes.name"), "a\uFFFDb")
}

// doTextRequest sends one request and returns its status and body. An empty
// token sends it without signing in.
func doTextRequest(c *qt.C, method, url, body, token string) (int, []byte) {
	c.Helper()
	var reader io.Reader
	if body != "" {
		reader = bytes.NewBufferString(body)
	}
	req, err := http.NewRequestWithContext(c.Context(), method, url, reader)
	c.Assert(err, qt.IsNil)
	req.Header.Set("Content-Type", "application/json")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := http.DefaultClient.Do(req)
	c.Assert(err, qt.IsNil)
	defer resp.Body.Close()
	respBody, err := io.ReadAll(resp.Body)
	c.Assert(err, qt.IsNil)
	return resp.StatusCode, respBody
}
