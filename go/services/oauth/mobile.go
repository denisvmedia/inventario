package oauth

import (
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/json"
	"strings"
	"time"

	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/secrets"
)

const mobileStatePrefix = "mobile1."
const mobileGrantTTL = time.Minute

// MobileState binds a browser authorization to the app's S256 challenge,
// provider, and tenant. The app keeps the verifier throughout the flow.
type MobileState struct {
	Provider  string `json:"p"`
	Tenant    string `json:"t"`
	Challenge string `json:"ch"`
	AppState  string `json:"s"`
	Debug     bool   `json:"d,omitempty"`
	// Purpose is empty for signing in. A grant serves only the purpose it was started for.
	Purpose string `json:"u,omitempty"`
	// Redirect skips the browser page. Older states always show the page.
	Redirect  bool  `json:"r,omitempty"`
	ExpiresAt int64 `json:"exp"`
}

type mobileGrant struct {
	MobileState
	Code string `json:"c"`
}

// ValidMobileProof accepts the canonical base64url representation of 32 bytes
// used by the app for its verifier, challenge, and correlation state.
func ValidMobileProof(value string) bool {
	if len(value) != 43 {
		return false
	}
	decoded, err := base64.RawURLEncoding.Strict().DecodeString(value)
	return err == nil && len(decoded) == 32
}

func IsMobileState(value string) bool { return strings.HasPrefix(value, mobileStatePrefix) }

func (s *StateSigner) SealMobileState(state MobileState) (string, error) {
	state.ExpiresAt = time.Now().Add(s.ttl).Unix()
	payload, err := json.Marshal(state)
	if err != nil {
		return "", err
	}
	sealed, err := secrets.EncryptString(s.mobileStateKey, string(payload))
	if err != nil {
		return "", err
	}
	return mobileStatePrefix + sealed, nil
}

func (s *StateSigner) OpenMobileState(raw string) (MobileState, error) {
	sealed, ok := strings.CutPrefix(raw, mobileStatePrefix)
	if !ok {
		return MobileState{}, ErrStateInvalid
	}
	payload, err := secrets.DecryptString(s.mobileStateKey, sealed)
	if err != nil {
		return MobileState{}, ErrStateInvalid
	}
	var state MobileState
	if err := json.Unmarshal([]byte(payload), &state); err != nil || state.ExpiresAt <= time.Now().Unix() {
		return MobileState{}, ErrStateInvalid
	}
	return state, nil
}

// SealMobileGrant keeps the provider code out of the app link. The provider
// consumes its authorization code once when the app redeems the grant.
//
// The grant starts with the mark of this server. Its host is the one of the
// redirect URL of the state's provider in providers: the state cookie belongs
// to one host, so the browser can only have started there. The Host header is
// not used, because a proxy can rewrite it.
func (s *StateSigner) SealMobileGrant(state MobileState, code string, providers *Registry) (string, error) {
	mark, err := mobileMarkOf(state, providers)
	if err != nil {
		return "", err
	}
	state.ExpiresAt = min(state.ExpiresAt, time.Now().Add(mobileGrantTTL).Unix())
	payload, err := json.Marshal(mobileGrant{MobileState: state, Code: code})
	if err != nil {
		return "", err
	}
	sealed, err := secrets.EncryptString(s.mobileGrantKey, string(payload))
	if err != nil {
		return "", err
	}
	return mark + sealed, nil
}

// OpenMobileGrant returns the state and the provider code of a grant. The mark
// has to be the one of this server, see SealMobileGrant. A grant without a mark
// is accepted, because an older pod makes one while a new version rolls out.
func (s *StateSigner) OpenMobileGrant(raw, verifier string, providers *Registry) (MobileState, string, error) {
	if !ValidMobileProof(verifier) {
		return MobileState{}, "", ErrStateInvalid
	}
	mark, sealed := "", raw
	if strings.HasPrefix(raw, mobileHostMarker) {
		if len(raw) < mobileHostMarkLength {
			return MobileState{}, "", ErrStateInvalid
		}
		mark, sealed = raw[:mobileHostMarkLength], raw[mobileHostMarkLength:]
	}
	payload, err := secrets.DecryptString(s.mobileGrantKey, sealed)
	if err != nil {
		return MobileState{}, "", ErrStateInvalid
	}
	var grant mobileGrant
	if err := json.Unmarshal([]byte(payload), &grant); err != nil || grant.ExpiresAt <= time.Now().Unix() {
		return MobileState{}, "", ErrStateInvalid
	}
	sum := sha256.Sum256([]byte(verifier))
	challenge := base64.RawURLEncoding.EncodeToString(sum[:])
	if subtle.ConstantTimeCompare([]byte(challenge), []byte(grant.Challenge)) != 1 {
		return MobileState{}, "", ErrStateInvalid
	}
	if mark != "" {
		own, err := mobileMarkOf(grant.MobileState, providers)
		if err != nil || own != mark {
			return MobileState{}, "", ErrStateInvalid
		}
	}
	return grant.MobileState, grant.Code, nil
}

func mobileMarkOf(state MobileState, providers *Registry) (string, error) {
	provider, ok := providers.Get(models.OAuthProvider(state.Provider))
	if !ok {
		return "", errxtrace.ClassifyNew("oauth: the provider of the native sign-in is not enabled")
	}
	return mobileHostMark(provider.RedirectURL())
}
