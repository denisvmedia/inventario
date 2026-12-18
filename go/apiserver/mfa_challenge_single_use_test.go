package apiserver_test

import (
	"net/http"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/services"
)

// A two-factor challenge signs in once: the second step that signs in puts
// the challenge on the token blacklist, and a later second step with the
// same challenge and another valid code is refused.

func withBlacklist(p *apiserver.AuthParams) {
	p.BlacklistService = services.NewInMemoryTokenBlacklister()
}

func TestLoginMFA_ChallengeSignsInOnce(t *testing.T) {
	c := qt.New(t)
	env := newSelfServiceEnv(c, withMFA, withBlacklist)
	backupCodes := env.enrollMFA(c)
	challenge := env.passwordStep(c)
	first := env.post(c, "/login/mfa", apiserver.LoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[0]})
	c.Assert(first.Code, qt.Equals, http.StatusOK, qt.Commentf(first.Body.String()))

	again := env.post(c, "/login/mfa", apiserver.LoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[1]})

	c.Assert(again.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(again.Body.String()))
}

func TestBackofficeLoginMFA_ChallengeSignsInOnce(t *testing.T) {
	c := qt.New(t)
	env := newBackofficeSessionEnv(c, true)
	backupCodes := env.enrollMFA(c)
	challenge := env.passwordStep(c)
	first := env.post(c, "/login/mfa", apiserver.BackofficeLoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[0]})
	c.Assert(first.Code, qt.Equals, http.StatusOK, qt.Commentf(first.Body.String()))

	again := env.post(c, "/login/mfa", apiserver.BackofficeLoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[1]})

	c.Assert(again.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(again.Body.String()))
	c.Assert(env.liveSessions(c), qt.HasLen, 1)
}
