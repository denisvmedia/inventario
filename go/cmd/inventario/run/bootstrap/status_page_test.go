package bootstrap_test

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/cmd/inventario/run/bootstrap"
)

func TestValidateStatusPageURL_Valid(t *testing.T) {
	cases := []struct {
		name string
		raw  string
		want string
	}{
		{name: "unset", raw: "", want: ""},
		{name: "blank", raw: "   ", want: ""},
		{name: "https", raw: "https://status.example.com", want: "https://status.example.com"},
		{name: "http with port and path", raw: "http://status.example.com:8080/inventario", want: "http://status.example.com:8080/inventario"},
		{name: "upper-case scheme", raw: "HTTPS://status.example.com", want: "HTTPS://status.example.com"},
		{name: "surrounding spaces trimmed", raw: "  https://status.example.com/  ", want: "https://status.example.com/"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			got, err := bootstrap.ValidateStatusPageURL(tc.raw)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.Equals, tc.want)
		})
	}
}

func TestValidateStatusPageURL_Invalid(t *testing.T) {
	cases := []struct {
		name            string
		raw             string
		wantErrContains string
	}{
		{name: "relative path", raw: "/status", wantErrContains: "must be an absolute http or https URL"},
		{name: "host without scheme", raw: "status.example.com", wantErrContains: "must be an absolute http or https URL"},
		{name: "javascript scheme", raw: "javascript:alert(1)", wantErrContains: "must be an absolute http or https URL"},
		{name: "ftp scheme", raw: "ftp://status.example.com", wantErrContains: "must be an absolute http or https URL"},
		{name: "mailto scheme", raw: "mailto:ops@example.com", wantErrContains: "must be an absolute http or https URL"},
		{name: "scheme without host", raw: "https:///status", wantErrContains: "the host is missing"},
		{name: "port without host", raw: "https://:8443/status", wantErrContains: "the host is missing"},
		{name: "credentials", raw: "https://ops:secret@status.example.com", wantErrContains: "must not contain a user name or password"},
		{name: "unparsable", raw: "https://status example.com", wantErrContains: "invalid status page URL"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			got, err := bootstrap.ValidateStatusPageURL(tc.raw)
			c.Assert(err, qt.ErrorMatches, ".*"+tc.wantErrContains+".*")
			c.Assert(got, qt.Equals, "")
		})
	}
}

// No error repeats a password: the errors end up in the startup log. Each
// input below fails a different check.
func TestValidateStatusPageURL_CredentialsNotEchoed(t *testing.T) {
	cases := []struct {
		name string
		raw  string
	}{
		{name: "credentials", raw: "https://ops:hunter2@status.example.com"},
		{name: "credentials and another scheme", raw: "ftp://ops:hunter2@status.example.com"},
		{name: "credentials without a host", raw: "https://ops:hunter2@:8443/x"},
		{name: "credentials in a URL that does not parse", raw: "https://ops:hunter2@status example.com"},
		{name: "credentials without a scheme", raw: "ops:hunter2@status.example.com"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			_, err := bootstrap.ValidateStatusPageURL(tc.raw)
			c.Assert(err, qt.IsNotNil)
			c.Assert(err.Error(), qt.Not(qt.Contains), "hunter2")
		})
	}
}
