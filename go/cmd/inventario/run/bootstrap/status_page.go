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
//
// The errors end up in the startup log, so none of them quotes the value: it
// may hold a password, also in a form url.Parse does not read as one, such as
// "ops:secret@status.example.com" without a scheme.
func ValidateStatusPageURL(raw string) (string, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "", nil
	}

	parsed, err := url.Parse(trimmed)
	if err != nil {
		if urlErr, ok := errors.AsType[*url.Error](err); ok {
			err = urlErr.Err
		}
		return "", fmt.Errorf("invalid status page URL: %w", err)
	}
	if parsed.User != nil {
		return "", errors.New("invalid status page URL: it must not contain a user name or password, because every visitor of the sign-in page can read it")
	}
	scheme := strings.ToLower(parsed.Scheme)
	if scheme != "http" && scheme != "https" {
		return "", errors.New("invalid status page URL: must be an absolute http or https URL")
	}
	if parsed.Hostname() == "" {
		return "", errors.New("invalid status page URL: the host is missing")
	}
	return trimmed, nil
}
