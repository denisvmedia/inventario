package aivision

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"sort"

	errxtrace "github.com/go-extras/errx/stacktrace"
)

// maxModelListBytes bounds the body of a model list.
const maxModelListBytes = 4 << 20

// MaxScanResponseBytes bounds the body of a scan answer the providers read.
// An answer holds at most a few thousand tokens of JSON, far below it; the
// bound stops an endpoint from making the server buffer an endless body. A
// longer body counts as a bad response.
const MaxScanResponseBytes = 8 << 20

// ReadScanResponse reads a scan answer up to MaxScanResponseBytes. A body
// that does not fit returns ErrProviderBadResponse.
func ReadScanResponse(body io.Reader) ([]byte, error) {
	data, err := io.ReadAll(io.LimitReader(body, MaxScanResponseBytes+1))
	if err != nil {
		return nil, errxtrace.Classify(ErrProviderUnavailable)
	}
	if len(data) > MaxScanResponseBytes {
		return nil, errxtrace.Classify(ErrProviderBadResponse)
	}
	return data, nil
}

// FetchModelList GETs a provider's model list (the shape both Anthropic and
// OpenAI answer: {"data": [{"id", "display_name"?}]}) with the given
// headers, and maps failures to the provider sentinels. The ids come back
// sorted. Shared by the providers' ListModels.
func FetchModelList(ctx context.Context, client *http.Client, url string, headers map[string]string) ([]ModelInfo, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, errxtrace.Wrap("build model list request", err)
	}
	req.Header.Set("Accept", "application/json")
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	resp, err := client.Do(req)
	if err != nil {
		if errors.Is(err, context.DeadlineExceeded) || errors.Is(err, context.Canceled) {
			return nil, errxtrace.Classify(ErrProviderTimeout)
		}
		return nil, errxtrace.Classify(ErrProviderUnavailable)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxModelListBytes))
	if err != nil {
		return nil, errxtrace.Classify(ErrProviderUnavailable)
	}
	switch {
	case resp.StatusCode == http.StatusUnauthorized || resp.StatusCode == http.StatusForbidden:
		return nil, errxtrace.Classify(ErrProviderAuth)
	case resp.StatusCode >= 300:
		return nil, errxtrace.Classify(ErrProviderUnavailable)
	}
	var list struct {
		Data []ModelInfo `json:"data"`
	}
	if err := json.Unmarshal(body, &list); err != nil {
		return nil, errxtrace.Classify(ErrProviderBadResponse)
	}
	out := make([]ModelInfo, 0, len(list.Data))
	for _, m := range list.Data {
		if m.ID != "" {
			out = append(out, m)
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].ID < out[j].ID })
	return out, nil
}
