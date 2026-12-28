package oauth_test

import (
	"encoding/json"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/services/oauth"
)

func TestMobileStateReturn(t *testing.T) {
	c := qt.New(t)
	signer, err := oauth.NewStateSigner([]byte("0123456789abcdef0123456789abcdef"))
	c.Assert(err, qt.IsNil)
	for _, tt := range []struct {
		name     string
		redirect bool
	}{
		{"older state without return mode shows the page", false},
		{"direct return to the app", true},
	} {
		c.Run(tt.name, func(c *qt.C) {
			state := oauth.MobileState{Provider: "oidc", Tenant: "home", Redirect: tt.redirect}
			if !tt.redirect {
				data, err := json.Marshal(state)
				c.Assert(err, qt.IsNil)
				c.Assert(string(data), qt.Not(qt.Contains), `"r":`)
			}
			raw, err := signer.SealMobileState(state)
			c.Assert(err, qt.IsNil)
			got, err := signer.OpenMobileState(raw)
			c.Assert(err, qt.IsNil)
			c.Assert(got.Redirect, qt.Equals, tt.redirect)
		})
	}
}
