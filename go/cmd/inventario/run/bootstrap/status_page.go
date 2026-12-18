package bootstrap

import (
	"errors"
	"fmt"
	"net/url"
	"strings"
)

// ValidateStatusPageURL checks the --status-page-url setting (#2150) and
// returns it trimmed. Empty means no status page and is valid. Anything else
// must be an absolute http or https URL with a host and without user
// information: the address is served to anonymous visitors on the sign-in
// screens and opened by their browsers, so a relative path, another scheme
// such as javascript: or credentials in the URL are refused at startup.
func ValidateStatusPageURL(raw string) (string, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "", nil
	}

	parsed, err := url.Parse(trimmed)
	if err != nil {
		return "", fmt.Errorf("invalid status page URL %q: %w", trimmed, err)
	}
	scheme := strings.ToLower(parsed.Scheme)
	if scheme != "http" && scheme != "https" {
		return "", fmt.Errorf("invalid status page URL %q: must be an absolute http or https URL", trimmed)
	}
	if parsed.Hostname() == "" {
		return "", fmt.Errorf("invalid status page URL %q: the host is missing", trimmed)
	}
	if parsed.User != nil {
		return "", errors.New("invalid status page URL: it must not contain a user name or password, because every visitor of the sign-in page can read it")
	}
	return trimmed, nil
}
