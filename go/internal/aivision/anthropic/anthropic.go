// Package anthropic implements aivision.Provider against Anthropic's
// Messages API (claude-sonnet-4-6 by default). Structured output comes
// through a single tool whose input_schema is the shared response schema.
// The request lets the model choose the tool (tool_choice "auto") and the
// system prompt tells it to answer only through that tool. Forcing the
// tool (tool_choice "tool") is refused with HTTP 400 by newer models such
// as claude-sonnet-5-5 and claude-opus-5-5 (#3170). A response without
// the tool call is a bad response, as before.
//
// Structured outputs (output_config.format) would guarantee the call
// without forcing, but the API refuses the response schema as too large
// to compile ("compiled grammar is too large"), and it does not take the
// schema's minimum, maximum and length bounds.
//
// The HTTP client is injectable so tests substitute a fake
// http.RoundTripper. The package NEVER logs the API key or the raw
// Authorization header.
package anthropic

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"time"

	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/internal/aivision"
)

// Name is the stable identifier this provider reports for the audit
// table and configuration discriminator.
const Name = "anthropic"

const (
	defaultBaseURL    = "https://api.anthropic.com"
	defaultAPIVersion = "2023-06-01"
	endpointMessages  = "/v1/messages"
	toolName          = "record_product_extraction"
	// toolInstruction follows the shared system prompt. With tool_choice
	// "auto" it is what makes the model answer through the tool.
	toolInstruction = "\n\nAnswer only by calling the " + toolName + " tool, exactly once."
)

// DefaultModel is the model used when no override is supplied via Config.
// Operators may override via AI_VISION_ANTHROPIC_MODEL.
const DefaultModel = "claude-sonnet-4-6"

// DefaultMaxTokens is the output-budget cap used when Config.MaxTokens is
// unset. It must comfortably hold a multi-line invoice: each product carries
// ~10 fields, so a handful of products already exceeds the old 1024 cap and
// the tool-use JSON gets truncated mid-array (→ an empty/partial extraction).
// 4096 holds well over a dozen products; operators raise it via
// AI_VISION_MAX_TOKENS for unusually long receipts. It is only a ceiling —
// the model stops once the products are emitted, so small scans don't pay.
const DefaultMaxTokens = 4096

// Config carries the runtime knobs. APIKey is required; Model defaults
// to DefaultModel; BaseURL defaults to the public API; HTTPClient
// defaults to a 30s-timeout client (separate from the per-call context
// deadline so a stuck TLS handshake still trips). MaxTokens caps the
// model's output budget.
type Config struct {
	APIKey     string
	Model      string
	BaseURL    string
	HTTPClient *http.Client
	MaxTokens  int
	// Effort goes into output_config.effort; empty leaves the model's
	// default (#3169).
	Effort string
}

// Provider is the Anthropic implementation of aivision.Provider.
type Provider struct {
	apiKey     string
	model      string
	baseURL    string
	httpClient *http.Client
	maxTokens  int
	effort     string
}

// New constructs a Provider from cfg. Returns ErrProviderAuth when APIKey is
// empty. This is NOT a silent downgrade to disabled: NewProvider propagates the
// error and wireCommodityScan treats a selected-but-keyless provider as a fatal
// boot error (fail-loud). Only the provider name "none"/"" disables the feature.
func New(cfg Config) (*Provider, error) {
	if cfg.APIKey == "" {
		return nil, errxtrace.Classify(aivision.ErrProviderAuth)
	}
	model := cfg.Model
	if model == "" {
		model = DefaultModel
	}
	baseURL := cfg.BaseURL
	if baseURL == "" {
		baseURL = defaultBaseURL
	}
	httpClient := cfg.HTTPClient
	if httpClient == nil {
		// Must exceed the service-layer per-call deadline (AI_VISION_TIMEOUT,
		// default 60s) so THAT context deadline is the binding one and a slow
		// multi-product extraction maps to a clean timeout, not a client cap.
		httpClient = &http.Client{Timeout: 90 * time.Second}
	}
	maxTokens := cfg.MaxTokens
	if maxTokens <= 0 {
		maxTokens = DefaultMaxTokens
	}
	return &Provider{
		apiKey:     cfg.APIKey,
		model:      model,
		baseURL:    baseURL,
		httpClient: httpClient,
		maxTokens:  maxTokens,
		effort:     cfg.Effort,
	}, nil
}

// Name implements aivision.Provider.
func (*Provider) Name() string { return Name }

// Model implements aivision.Provider. Returns the resolved model id
// (the constructor falls back to DefaultModel when Config.Model is
// empty) so the audit row records the actual upstream variant.
func (p *Provider) Model() string { return p.model }

// Scan implements aivision.Provider by issuing a single Messages request
// that asks for the extraction tool.
func (p *Provider) Scan(ctx context.Context, req aivision.ScanRequest) (*aivision.ScanResult, error) {
	if len(req.Photos) == 0 {
		return nil, errxtrace.Classify(aivision.ErrProviderBadResponse)
	}

	payload := p.buildPayload(req)

	body, err := json.Marshal(payload)
	if err != nil {
		return nil, errxtrace.Wrap("marshal anthropic request", err)
	}

	httpReq, err := http.NewRequestWithContext(ctx, http.MethodPost, p.baseURL+endpointMessages, bytes.NewReader(body))
	if err != nil {
		return nil, errxtrace.Wrap("build anthropic request", err)
	}
	httpReq.Header.Set("Content-Type", "application/json")
	httpReq.Header.Set("Accept", "application/json")
	httpReq.Header.Set("X-Api-Key", p.apiKey)
	httpReq.Header.Set("Anthropic-Version", defaultAPIVersion)

	start := time.Now()
	resp, err := p.httpClient.Do(httpReq)
	latency := time.Since(start)
	if err != nil {
		// Context-cancellation / deadline gets its own sentinel so the
		// service maps to a 504 instead of a generic 502.
		if errors.Is(err, context.DeadlineExceeded) || errors.Is(err, context.Canceled) {
			return nil, errxtrace.Classify(aivision.ErrProviderTimeout)
		}
		return nil, errxtrace.Classify(aivision.ErrProviderUnavailable)
	}
	defer resp.Body.Close()

	respBody, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, errxtrace.Classify(aivision.ErrProviderUnavailable)
	}

	if resp.StatusCode == http.StatusUnauthorized || resp.StatusCode == http.StatusForbidden {
		return nil, errxtrace.Classify(aivision.ErrProviderAuth)
	}
	if resp.StatusCode == http.StatusRequestTimeout || resp.StatusCode == http.StatusGatewayTimeout {
		return nil, errxtrace.Classify(aivision.ErrProviderTimeout)
	}
	if resp.StatusCode >= 400 {
		return nil, errxtrace.Classify(aivision.ErrProviderUnavailable)
	}

	result, err := parseResponse(respBody, len(req.Photos))
	if err != nil {
		return nil, err
	}
	result.LatencyMS = latency.Milliseconds()
	return result, nil
}

// anthropicRequest is the JSON shape POSTed to /v1/messages.
type anthropicRequest struct {
	Model      string            `json:"model"`
	MaxTokens  int               `json:"max_tokens"`
	System     string            `json:"system,omitempty"`
	Messages   []messagePayload  `json:"messages"`
	Tools      []toolDeclaration `json:"tools"`
	ToolChoice toolChoicePayload `json:"tool_choice"`
	// OutputConfig carries the effort; nil sends no output_config.
	OutputConfig *outputConfigPayload `json:"output_config,omitempty"`
}

type outputConfigPayload struct {
	Effort string `json:"effort"`
}

type messagePayload struct {
	Role    string         `json:"role"`
	Content []contentBlock `json:"content"`
}

type contentBlock struct {
	Type   string       `json:"type"`
	Text   string       `json:"text,omitempty"`
	Source *sourceBlock `json:"source,omitempty"`
}

// sourceBlock is the base64 payload carried by both an "image" and a
// "document" content block — Anthropic uses the identical
// {type,media_type,data} shape for each, only the parent block's Type
// differs (image vs document, #1983 Part B).
type sourceBlock struct {
	Type      string `json:"type"`
	MediaType string `json:"media_type"`
	Data      string `json:"data"`
}

type toolDeclaration struct {
	Name        string         `json:"name"`
	Description string         `json:"description"`
	InputSchema map[string]any `json:"input_schema"`
}

type toolChoicePayload struct {
	Type string `json:"type"`
}

// anthropicResponse is the slice of the upstream response shape we read.
// We only need usage + content[].input on the tool_use block, plus
// stop_reason to detect a max_tokens truncation.
type anthropicResponse struct {
	Content    []anthropicResponseBlock `json:"content"`
	Usage      *anthropicUsage          `json:"usage,omitempty"`
	StopReason string                   `json:"stop_reason"`
}

type anthropicResponseBlock struct {
	Type  string          `json:"type"`
	Input json.RawMessage `json:"input,omitempty"`
}

type anthropicUsage struct {
	InputTokens  int `json:"input_tokens"`
	OutputTokens int `json:"output_tokens"`
}

func (p *Provider) buildPayload(req aivision.ScanRequest) *anthropicRequest {
	content := make([]contentBlock, 0, 2*len(req.Photos)+1)
	for i, photo := range req.Photos {
		// A PDF rides in a "document" block; an image rides in an
		// "image" block. The base64 source payload is byte-identical
		// either way (see sourceBlock). The label before it names the
		// file the per-file suggestion refers to.
		blockType := "image"
		if photo.IsPDF() {
			blockType = "document"
		}
		content = append(content, contentBlock{Type: "text", Text: aivision.FileLabel(i)}, contentBlock{
			Type: blockType,
			Source: &sourceBlock{
				Type:      "base64",
				MediaType: photo.ContentType,
				Data:      base64.StdEncoding.EncodeToString(photo.Data),
			},
		})
	}
	content = append(content, contentBlock{
		Type: "text",
		Text: aivision.UserPromptHeader(req),
	})

	payload := &anthropicRequest{
		Model:     p.model,
		MaxTokens: p.maxTokens,
		System:    aivision.SystemPrompt + toolInstruction,
		Messages: []messagePayload{
			{Role: "user", Content: content},
		},
		Tools: []toolDeclaration{
			{
				Name:        toolName,
				Description: "Record the structured product extraction the assistant inferred from the photos or documents.",
				InputSchema: aivision.ResponseSchema(req),
			},
		},
		ToolChoice: toolChoicePayload{Type: "auto"},
	}
	if p.effort != "" {
		payload.OutputConfig = &outputConfigPayload{Effort: p.effort}
	}
	return payload
}

// parseResponse walks the response content blocks for the tool_use call
// and converts the tool input JSON into the shared ScanResult shape.
// fileCount is the number of files the request carried.
func parseResponse(body []byte, fileCount int) (*aivision.ScanResult, error) {
	var resp anthropicResponse
	if err := json.Unmarshal(body, &resp); err != nil {
		return nil, errxtrace.Classify(aivision.ErrProviderBadResponse)
	}
	// max_tokens truncates the tool-use JSON mid-array, yielding an empty or
	// partial extraction (the classic "single product works, a multi-line
	// invoice comes back blank"). Log it loudly so the fix is obvious: raise
	// AI_VISION_MAX_TOKENS.
	if resp.StopReason == "max_tokens" {
		slog.Warn("aivision anthropic response hit max_tokens; extraction may be truncated — raise AI_VISION_MAX_TOKENS",
			"stop_reason", resp.StopReason)
	}
	for _, block := range resp.Content {
		if block.Type != "tool_use" || len(block.Input) == 0 {
			continue
		}
		result, err := aivision.ToScanResult(block.Input, fileCount)
		if err != nil {
			return nil, errxtrace.Classify(aivision.ErrProviderBadResponse)
		}
		if resp.Usage != nil {
			result.UsedTokens = resp.Usage.InputTokens + resp.Usage.OutputTokens
		}
		return result, nil
	}
	return nil, errxtrace.Classify(aivision.ErrProviderBadResponse)
}

// Compile-time check that the constructor result satisfies the
// Provider interface.
var _ aivision.Provider = (*Provider)(nil)

// init wires the anthropic provider into the aivision registry so
// callers can select it by name via aivision.NewProvider. Standard
// registry-pattern init; side-effect imports in the bootstrap layer
// bring this runtime registration into the binary.
//
//nolint:gochecknoinits // standard registry-pattern provider registration
func init() {
	aivision.RegisterProvider(Name, func(cfg aivision.ProviderConfig) (aivision.Provider, error) {
		return New(Config{
			APIKey:     cfg.AnthropicAPIKey,
			Model:      cfg.AnthropicModel,
			BaseURL:    cfg.AnthropicBaseURL,
			HTTPClient: cfg.HTTPClient,
			MaxTokens:  cfg.MaxTokens,
			Effort:     cfg.Effort,
		})
	})
}

// MarshalTestPayload returns the JSON body the provider would POST for
// the given request, without performing any network I/O. Used by the
// unit test to assert the wire shape.
func (p *Provider) MarshalTestPayload(req aivision.ScanRequest) ([]byte, error) {
	payload := p.buildPayload(req)
	return json.Marshal(payload)
}

// ListModels implements aivision.ModelLister: GET /v1/models with the key.
// The list holds at most 1000 models, more than Anthropic offers.
func (p *Provider) ListModels(ctx context.Context) ([]aivision.ModelInfo, error) {
	return aivision.FetchModelList(ctx, p.httpClient, p.baseURL+"/v1/models?limit=1000", map[string]string{
		"X-Api-Key":         p.apiKey,
		"Anthropic-Version": defaultAPIVersion,
	})
}

var _ aivision.ModelLister = (*Provider)(nil)
