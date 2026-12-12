package internal_test

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/cmd/inventario/backoffice/mfa/internal"
)

func TestResolveJWTSecret(t *testing.T) {
	const flag = "flag-secret-flag-secret-flag-sec"
	const own = "own-secret-own-secret-own-secret"
	const server = "server-secret-server-secret-serv"
	tests := []struct {
		name, flag, own, server, want string
	}{
		{name: "flag first", flag: flag, own: own, server: server, want: flag},
		{name: "own variable", own: own, server: server, want: own},
		{name: "server variable", server: server, want: server},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			t.Setenv(internal.EnvJWTSecret, tt.own)
			t.Setenv(internal.EnvServerJWTSecret, tt.server)
			got, err := internal.ResolveJWTSecret(tt.flag)
			c.Assert(err, qt.IsNil)
			c.Assert(string(got), qt.Equals, tt.want)
		})
	}
}

func TestResolveJWTSecret_Missing(t *testing.T) {
	c := qt.New(t)
	t.Setenv(internal.EnvJWTSecret, "")
	t.Setenv(internal.EnvServerJWTSecret, "")
	_, err := internal.ResolveJWTSecret("")
	c.Assert(err, qt.ErrorMatches, `.*INVENTARIO_RUN_JWT_SECRET.*`)

	_, err = internal.ResolveJWTSecret("short")
	c.Assert(err, qt.ErrorMatches, `.*too short.*`)
}
