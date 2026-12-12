package aivision

import "context"

// ModelInfo is one model a provider offers: its id, which goes into the
// model setting, and a display name when the provider gives one.
type ModelInfo struct {
	ID          string `json:"id"`
	DisplayName string `json:"display_name,omitempty"`
}

// ModelLister is implemented by providers that can list the models their
// key may use (#3169). The back office offers them when an admin picks a
// tenant provider's model. Errors use the provider sentinels: ErrProviderAuth
// for a refused key, ErrProviderTimeout, ErrProviderUnavailable otherwise.
type ModelLister interface {
	ListModels(ctx context.Context) ([]ModelInfo, error)
}
