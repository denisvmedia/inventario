package anthropic_test

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/internal/aivision"
	"go.5x5.cz/inventario/internal/aivision/anthropic"
)

// fakeRoundTripper lets tests intercept the upstream call without
// touching the network. The handler receives the raw http.Request and
// returns an http.Response (or an error). Tests assert against the
// captured request and stub the response.
type fakeRoundTripper struct {
	handler func(req *http.Request) (*http.Response, error)
	last    *http.Request
	body    []byte
}

func (f *fakeRoundTripper) RoundTrip(req *http.Request) (*http.Response, error) {
	if req.Body != nil {
		body, _ := io.ReadAll(req.Body)
		_ = req.Body.Close()
		f.body = body
		// Reattach a fresh body in case downstream code expects to read it.
		req.Body = io.NopCloser(bytes.NewReader(body))
	}
	f.last = req
	return f.handler(req)
}

func newFakeClient(handler func(*http.Request) (*http.Response, error)) (*http.Client, *fakeRoundTripper) {
	rt := &fakeRoundTripper{handler: handler}
	return &http.Client{Transport: rt, Timeout: 5 * time.Second}, rt
}

func mustResponse(status int, body string) *http.Response {
	return &http.Response{
		StatusCode: status,
		Body:       io.NopCloser(strings.NewReader(body)),
		Header:     http.Header{"Content-Type": []string{"application/json"}},
	}
}

// happyResponse builds the upstream message body containing a single
// tool_use block carrying a valid extraction.
func happyResponse() string {
	payload := map[string]any{
		"content": []map[string]any{
			{
				"type": "tool_use",
				"name": "record_product_extraction",
				"input": map[string]any{
					"fields": map[string]any{
						"name":           map[string]any{"value": "Test Item", "confidence": 0.9},
						"original_price": map[string]any{"value": 99.5, "confidence": 0.8},
					},
				},
			},
		},
		"usage": map[string]any{"input_tokens": 100, "output_tokens": 20},
	}
	raw, _ := json.Marshal(payload)
	return string(raw)
}

func TestAnthropicProvider_HappyPath(t *testing.T) {
	c := qt.New(t)

	client, rt := newFakeClient(func(_ *http.Request) (*http.Response, error) {
		return mustResponse(200, happyResponse()), nil
	})

	provider, err := anthropic.New(anthropic.Config{
		APIKey:     "sk-test-key",
		Model:      "claude-test",
		HTTPClient: client,
	})
	c.Assert(err, qt.IsNil)

	result, err := provider.Scan(context.Background(), aivision.ScanRequest{
		Photos: []aivision.PhotoInput{{ContentType: "image/jpeg", Data: []byte("test-bytes")}},
	})
	c.Assert(err, qt.IsNil)
	c.Assert(result.Fields["name"].Value, qt.Equals, "Test Item")
	c.Assert(result.Fields["original_price"].Value, qt.Equals, 99.5)
	c.Assert(result.UsedTokens, qt.Equals, 120)

	// Request shape: the api key and version headers are set.
	c.Assert(rt.last.Header.Get("X-Api-Key"), qt.Equals, "sk-test-key")
	c.Assert(rt.last.Header.Get("Anthropic-Version"), qt.Not(qt.Equals), "")

	// Key cannot be logged — verify it does not appear in any common
	// logging-adjacent header we set. (Defensive: catches accidental
	// echo into Authorization.)
	c.Assert(rt.last.Header.Get("Authorization"), qt.Equals, "")
}

func TestAnthropicProvider_AuthFailure(t *testing.T) {
	c := qt.New(t)

	client, _ := newFakeClient(func(_ *http.Request) (*http.Response, error) {
		return mustResponse(401, `{"error":"unauthorized"}`), nil
	})

	provider, err := anthropic.New(anthropic.Config{APIKey: "sk-test", HTTPClient: client})
	c.Assert(err, qt.IsNil)

	_, err = provider.Scan(context.Background(), aivision.ScanRequest{
		Photos: []aivision.PhotoInput{{ContentType: "image/jpeg", Data: []byte("x")}},
	})
	c.Assert(err, qt.ErrorIs, aivision.ErrProviderAuth)
}

func TestAnthropicProvider_RateLimited(t *testing.T) {
	c := qt.New(t)

	client, _ := newFakeClient(func(_ *http.Request) (*http.Response, error) {
		return mustResponse(429, `{"error":"rate"}`), nil
	})

	provider, _ := anthropic.New(anthropic.Config{APIKey: "sk-test", HTTPClient: client})
	_, err := provider.Scan(context.Background(), aivision.ScanRequest{
		Photos: []aivision.PhotoInput{{ContentType: "image/jpeg", Data: []byte("x")}},
	})
	c.Assert(err, qt.ErrorIs, aivision.ErrProviderUnavailable)
}

func TestAnthropicProvider_ServerError(t *testing.T) {
	c := qt.New(t)

	client, _ := newFakeClient(func(_ *http.Request) (*http.Response, error) {
		return mustResponse(500, `{"error":"boom"}`), nil
	})

	provider, _ := anthropic.New(anthropic.Config{APIKey: "sk-test", HTTPClient: client})
	_, err := provider.Scan(context.Background(), aivision.ScanRequest{
		Photos: []aivision.PhotoInput{{ContentType: "image/jpeg", Data: []byte("x")}},
	})
	c.Assert(err, qt.ErrorIs, aivision.ErrProviderUnavailable)
}

func TestAnthropicProvider_Timeout(t *testing.T) {
	c := qt.New(t)

	client, _ := newFakeClient(func(_ *http.Request) (*http.Response, error) {
		return nil, context.DeadlineExceeded
	})

	provider, _ := anthropic.New(anthropic.Config{APIKey: "sk-test", HTTPClient: client})
	_, err := provider.Scan(context.Background(), aivision.ScanRequest{
		Photos: []aivision.PhotoInput{{ContentType: "image/jpeg", Data: []byte("x")}},
	})
	c.Assert(err, qt.ErrorIs, aivision.ErrProviderTimeout)
}

func TestAnthropicProvider_BadResponseShape(t *testing.T) {
	c := qt.New(t)

	client, _ := newFakeClient(func(_ *http.Request) (*http.Response, error) {
		return mustResponse(200, `{"content":[{"type":"text"}]}`), nil
	})

	provider, _ := anthropic.New(anthropic.Config{APIKey: "sk-test", HTTPClient: client})
	_, err := provider.Scan(context.Background(), aivision.ScanRequest{
		Photos: []aivision.PhotoInput{{ContentType: "image/jpeg", Data: []byte("x")}},
	})
	c.Assert(err, qt.ErrorIs, aivision.ErrProviderBadResponse)
}

func TestAnthropicProvider_EmptyAPIKey(t *testing.T) {
	c := qt.New(t)

	_, err := anthropic.New(anthropic.Config{})
	c.Assert(err, qt.ErrorIs, aivision.ErrProviderAuth)
}

func TestAnthropicProvider_MarshalTestPayload(t *testing.T) {
	c := qt.New(t)

	provider, err := anthropic.New(anthropic.Config{APIKey: "sk-test"})
	c.Assert(err, qt.IsNil)

	body, err := provider.MarshalTestPayload(aivision.ScanRequest{
		Photos:                []aivision.PhotoInput{{ContentType: "image/png", Data: []byte("photo-bytes")}},
		PreferredCurrencyCode: "USD",
	})
	c.Assert(err, qt.IsNil)

	// The schema tool is offered, the model chooses it ("auto"), and the
	// system prompt asks for it. Newer models refuse a forced tool_choice
	// ("tool" or "any") with HTTP 400 (#3170).
	var payload struct {
		System string `json:"system"`
		Tools  []struct {
			Name string `json:"name"`
		} `json:"tools"`
		ToolChoice map[string]any `json:"tool_choice"`
	}
	c.Assert(json.Unmarshal(body, &payload), qt.IsNil)
	c.Assert(payload.Tools, qt.HasLen, 1)
	c.Check(payload.Tools[0].Name, qt.Equals, "record_product_extraction")
	c.Check(payload.ToolChoice, qt.DeepEquals, map[string]any{"type": "auto"})
	c.Check(strings.HasSuffix(payload.System, "Answer only by calling the record_product_extraction tool, exactly once."), qt.IsTrue)
	c.Check(payload.System, qt.Contains, aivision.SystemPrompt)
}

// TestAnthropicProvider_SkipsThinkingBeforeTheToolCall: models that think
// by default put a thinking block before the tool call; the extraction is
// read from the tool call.
func TestAnthropicProvider_SkipsThinkingBeforeTheToolCall(t *testing.T) {
	c := qt.New(t)

	response := `{"content":[{"type":"thinking","thinking":"","signature":"sig"},` +
		`{"type":"tool_use","name":"record_product_extraction","input":{"items":[{"name":{"value":"Kettle","confidence":0.9}}]}}],` +
		`"stop_reason":"tool_use","usage":{"input_tokens":10,"output_tokens":5}}`
	client, _ := newFakeClient(func(_ *http.Request) (*http.Response, error) {
		return mustResponse(200, response), nil
	})
	provider, err := anthropic.New(anthropic.Config{APIKey: "sk-test", HTTPClient: client})
	c.Assert(err, qt.IsNil)

	result, err := provider.Scan(context.Background(), aivision.ScanRequest{
		Photos: []aivision.PhotoInput{{ContentType: "image/jpeg", Data: []byte("x")}},
	})
	c.Assert(err, qt.IsNil)
	c.Assert(result.Fields["name"].Value, qt.Equals, "Kettle")
	c.Assert(result.UsedTokens, qt.Equals, 15)
}

// TestAnthropicProvider_TextAnswerIsABadResponse: with tool_choice "auto"
// the model could answer in prose; that is a bad response, never a guess.
func TestAnthropicProvider_TextAnswerIsABadResponse(t *testing.T) {
	c := qt.New(t)

	client, _ := newFakeClient(func(_ *http.Request) (*http.Response, error) {
		return mustResponse(200, `{"content":[{"type":"text","text":"It is a kettle."}],"stop_reason":"end_turn"}`), nil
	})
	provider, err := anthropic.New(anthropic.Config{APIKey: "sk-test", HTTPClient: client})
	c.Assert(err, qt.IsNil)

	_, err = provider.Scan(context.Background(), aivision.ScanRequest{
		Photos: []aivision.PhotoInput{{ContentType: "image/jpeg", Data: []byte("x")}},
	})
	c.Assert(err, qt.ErrorIs, aivision.ErrProviderBadResponse)
}

func TestAnthropicProvider_PDFDocumentBlock(t *testing.T) {
	c := qt.New(t)

	provider, err := anthropic.New(anthropic.Config{APIKey: "sk-test"})
	c.Assert(err, qt.IsNil)

	body, err := provider.MarshalTestPayload(aivision.ScanRequest{
		Photos: []aivision.PhotoInput{
			{Filename: "receipt.pdf", ContentType: "application/pdf", Data: []byte("%PDF-1.7")},
		},
	})
	c.Assert(err, qt.IsNil)

	// A PDF (#1983) rides in a "document" content block whose base64
	// source carries the application/pdf media_type — never an "image"
	// block, which the upstream API rejects for non-image media types.
	c.Assert(string(body), qt.Contains, `"type":"document"`)
	c.Assert(string(body), qt.Contains, `"media_type":"application/pdf"`)
	c.Assert(string(body), qt.Not(qt.Contains), `"type":"image"`)
}

// TestAnthropicProvider_LabelsEachFile: every file is preceded by its
// "File N" label, so the model can name the file a suggestion is about.
func TestAnthropicProvider_LabelsEachFile(t *testing.T) {
	c := qt.New(t)

	provider, err := anthropic.New(anthropic.Config{APIKey: "sk-test"})
	c.Assert(err, qt.IsNil)

	body, err := provider.MarshalTestPayload(aivision.ScanRequest{
		Photos: []aivision.PhotoInput{
			{Filename: "kettle.jpg", ContentType: "image/jpeg", Data: []byte("jpeg")},
			{Filename: "invoice.pdf", ContentType: "application/pdf", Data: []byte("%PDF-1.7")},
		},
	})
	c.Assert(err, qt.IsNil)

	var payload struct {
		Messages []struct {
			Content []struct {
				Type string `json:"type"`
				Text string `json:"text"`
			} `json:"content"`
		} `json:"messages"`
	}
	c.Assert(json.Unmarshal(body, &payload), qt.IsNil)
	c.Assert(payload.Messages, qt.HasLen, 1)
	blocks := payload.Messages[0].Content
	c.Assert(blocks, qt.HasLen, 5)
	c.Check(blocks[0].Text, qt.Equals, "File 0")
	c.Check(blocks[1].Type, qt.Equals, "image")
	c.Check(blocks[2].Text, qt.Equals, "File 1")
	c.Check(blocks[3].Type, qt.Equals, "document")
	c.Check(blocks[4].Text, qt.Contains, "labeled File 0 to File 1")
}

// TestAnthropicProvider_ParsesFileSuggestions: the per-file suggestions of
// the tool call reach the result, checked against the files of the request.
func TestAnthropicProvider_ParsesFileSuggestions(t *testing.T) {
	c := qt.New(t)

	response := map[string]any{
		"content": []map[string]any{{
			"type": "tool_use",
			"name": "record_product_extraction",
			"input": map[string]any{
				"items": []any{map[string]any{"name": map[string]any{"value": "Kettle", "confidence": 0.9}}},
				"files": []any{
					map[string]any{
						"index":         0,
						"document_type": map[string]any{"value": "invoice", "confidence": 0.9},
						"title":         map[string]any{"value": "Bosch invoice, March 2024", "confidence": 0.8},
					},
					map[string]any{"index": 3, "title": map[string]any{"value": "No such file", "confidence": 0.8}},
				},
			},
		}},
	}
	raw, err := json.Marshal(response)
	c.Assert(err, qt.IsNil)
	client, _ := newFakeClient(func(_ *http.Request) (*http.Response, error) {
		return mustResponse(200, string(raw)), nil
	})
	provider, err := anthropic.New(anthropic.Config{APIKey: "sk-test", HTTPClient: client})
	c.Assert(err, qt.IsNil)

	result, err := provider.Scan(context.Background(), aivision.ScanRequest{
		Photos: []aivision.PhotoInput{{Filename: "invoice.pdf", ContentType: "application/pdf", Data: []byte("%PDF-1.7")}},
	})
	c.Assert(err, qt.IsNil)
	c.Assert(result.Files, qt.DeepEquals, []aivision.FileGuess{{
		Index:        0,
		DocumentType: &aivision.FieldGuess{Value: "invoice", Confidence: 0.9},
		Title:        &aivision.FieldGuess{Value: "Bosch invoice, March 2024", Confidence: 0.8},
	}})
	c.Assert(result.Warnings, qt.HasLen, 1)
	c.Check(result.Warnings[0].Field, qt.Equals, aivision.FieldNameFiles)
}

// TestAnthropicProvider_ListModels: the model list comes from GET
// /v1/models with the key and the API version, sorted by id (#3169).
func TestAnthropicProvider_ListModels(t *testing.T) {
	c := qt.New(t)

	client, rt := newFakeClient(func(_ *http.Request) (*http.Response, error) {
		return mustResponse(200, `{"data":[{"id":"claude-sonnet-5-5","display_name":"Claude Sonnet 5.5"},{"id":"claude-haiku-5-5","display_name":"Claude Haiku 5.5"}]}`), nil
	})
	provider, err := anthropic.New(anthropic.Config{APIKey: "sk-test", HTTPClient: client, BaseURL: "https://llm.example.com"})
	c.Assert(err, qt.IsNil)

	models, err := provider.ListModels(context.Background())
	c.Assert(err, qt.IsNil)
	c.Assert(models, qt.DeepEquals, []aivision.ModelInfo{
		{ID: "claude-haiku-5-5", DisplayName: "Claude Haiku 5.5"},
		{ID: "claude-sonnet-5-5", DisplayName: "Claude Sonnet 5.5"},
	})
	c.Assert(rt.last.Method, qt.Equals, http.MethodGet)
	c.Assert(rt.last.URL.String(), qt.Equals, "https://llm.example.com/v1/models?limit=1000")
	c.Assert(rt.last.Header.Get("X-Api-Key"), qt.Equals, "sk-test")
	c.Assert(rt.last.Header.Get("Anthropic-Version"), qt.Not(qt.Equals), "")
}

func TestAnthropicProvider_ListModels_RefusedKey(t *testing.T) {
	c := qt.New(t)
	client, _ := newFakeClient(func(_ *http.Request) (*http.Response, error) {
		return mustResponse(401, `{"error":"unauthorized"}`), nil
	})
	provider, err := anthropic.New(anthropic.Config{APIKey: "sk-test", HTTPClient: client})
	c.Assert(err, qt.IsNil)
	_, err = provider.ListModels(context.Background())
	c.Assert(err, qt.ErrorIs, aivision.ErrProviderAuth)
}

// TestAnthropicProvider_Effort: an effort goes into output_config.effort;
// without one, no output_config is sent and the model's default applies.
func TestAnthropicProvider_Effort(t *testing.T) {
	c := qt.New(t)
	req := aivision.ScanRequest{Photos: []aivision.PhotoInput{{ContentType: "image/png", Data: []byte("x")}}}

	withEffort, err := anthropic.New(anthropic.Config{APIKey: "sk-test", Effort: "low"})
	c.Assert(err, qt.IsNil)
	body, err := withEffort.MarshalTestPayload(req)
	c.Assert(err, qt.IsNil)
	var payload struct {
		OutputConfig map[string]any `json:"output_config"`
	}
	c.Assert(json.Unmarshal(body, &payload), qt.IsNil)
	c.Assert(payload.OutputConfig, qt.DeepEquals, map[string]any{"effort": "low"})

	plain, err := anthropic.New(anthropic.Config{APIKey: "sk-test"})
	c.Assert(err, qt.IsNil)
	body, err = plain.MarshalTestPayload(req)
	c.Assert(err, qt.IsNil)
	c.Assert(string(body), qt.Not(qt.Contains), "output_config")
}

func TestAnthropicProvider_OversizedAnswerIsABadResponse(t *testing.T) {
	c := qt.New(t)

	client, _ := newFakeClient(func(_ *http.Request) (*http.Response, error) {
		return mustResponse(200, `{"content":"`+strings.Repeat("x", aivision.MaxScanResponseBytes)+`"}`), nil
	})

	provider, _ := anthropic.New(anthropic.Config{APIKey: "sk-test", HTTPClient: client})
	_, err := provider.Scan(context.Background(), aivision.ScanRequest{
		Photos: []aivision.PhotoInput{{ContentType: "image/jpeg", Data: []byte("x")}},
	})
	c.Assert(err, qt.ErrorIs, aivision.ErrProviderBadResponse)
}
