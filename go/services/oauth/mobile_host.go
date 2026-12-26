package oauth

import (
	"crypto/sha256"
	"encoding/base64"
	"net/netip"
	"net/url"
	"strings"
	"unicode"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"golang.org/x/net/idna"
)

// A grant for a native app starts with the mark of the server that made it:
//
//	h1-<base64url(SHA-256(host)), 43 characters><sealed grant>
//
// The app compares the mark with the host of its own connection before it
// sends the grant, so a sign-in finishes only at the server it was started on.
// A sealed grant alone starts with "A", because its first byte is the version
// of the ciphertext, so the two forms cannot be confused.
const (
	mobileHostMarker     = "h1-"
	mobileHostMarkLength = len(mobileHostMarker) + 43
)

// mobileHostProfile takes the hosts that the apps can connect to, also those
// with an underscore or with a hyphen at the edge of a label.
var mobileHostProfile = idna.New(
	idna.MapForLookup(), idna.Transitional(false), idna.StrictDomainName(false), idna.CheckHyphens(false),
)

// mobileHostMark returns the mark of the server at address.
func mobileHostMark(address string) (string, error) {
	host, err := mobileHost(address)
	if err != nil {
		return "", err
	}
	sum := sha256.Sum256([]byte(host))
	return mobileHostMarker + base64.RawURLEncoding.EncodeToString(sum[:]), nil
}

// mobileHost returns the host of an address in the only form that is compared:
//
//   - lower case, and punycode for letters outside ASCII,
//   - no port, and no dot at the end,
//   - an IPv6 address in its short form (RFC 5952) and without brackets, and
//     as IPv4 when it stands for an IPv4 address.
//
// The apps follow the same rule, and apps/parity/vectors/oauth-return.json has
// the cases for it.
func mobileHost(address string) (string, error) {
	parsed, err := url.Parse(address)
	if err != nil {
		return "", errxtrace.Wrap("oauth: server address", err)
	}
	host := parsed.Hostname()
	if ip, err := netip.ParseAddr(host); err == nil {
		return ip.Unmap().String(), nil
	}
	if strings.ContainsFunc(host, func(r rune) bool { return r > unicode.MaxASCII }) {
		if host, err = mobileHostProfile.ToASCII(host); err != nil {
			return "", errxtrace.Wrap("oauth: server host", err)
		}
	}
	host = strings.TrimSuffix(strings.ToLower(host), ".")
	if host == "" {
		return "", errxtrace.ClassifyNew("oauth: the server address has no host")
	}
	return host, nil
}
