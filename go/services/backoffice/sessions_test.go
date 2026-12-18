package backoffice_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/backoffice"
)

// A change of an operator's second factor from the CLI ends their
// back-office sessions, as a change of the second factor does on the tenant
// plane: it revokes their refresh tokens and stamps them in the blacklist
// the service was given.

const sessionsOperatorEmail = "ops@example.com"

// seedSession stores a live back-office refresh token for the operator and
// returns its hash.
func seedSession(c *qt.C, fs *registry.FactorySet, operatorID string) string {
	c.Helper()
	_, hash, err := models.GenerateRefreshToken()
	c.Assert(err, qt.IsNil)
	_, err = fs.BackofficeRefreshTokenRegistry.Create(context.Background(), models.BackofficeRefreshToken{
		BackofficeUserID: operatorID,
		TokenHash:        hash,
		ExpiresAt:        time.Now().Add(time.Hour),
	})
	c.Assert(err, qt.IsNil)
	return hash
}

func operatorID(c *qt.C, fs *registry.FactorySet) string {
	c.Helper()
	user, err := fs.BackofficeUserRegistry.GetByEmail(context.Background(), sessionsOperatorEmail)
	c.Assert(err, qt.IsNil)
	return user.ID
}

func sessionRevoked(c *qt.C, fs *registry.FactorySet, hash string) bool {
	c.Helper()
	token, err := fs.BackofficeRefreshTokenRegistry.GetByHash(context.Background(), hash)
	c.Assert(err, qt.IsNil)
	return token.RevokedAt != nil
}

func operatorStamped(c *qt.C, blacklist services.TokenBlacklister, id string) bool {
	c.Helper()
	_, stamped, err := blacklist.UserBlacklistedSince(context.Background(), services.BackofficeBlacklistKey(id))
	c.Assert(err, qt.IsNil)
	return stamped
}

func TestDisableMFA_EndsTheOperatorsSessions(t *testing.T) {
	c := qt.New(t)
	fs := setupMemoryAsPostgres(c)
	svc := newService(c)
	blacklist := services.NewInMemoryTokenBlacklister()
	svc.SetTokenBlacklist(blacklist, time.Hour)
	seedOperator(c, svc, sessionsOperatorEmail)
	_, err := svc.SetupMFA(context.Background(), newMFAService(c), backoffice.MFASetupRequest{Email: sessionsOperatorEmail})
	c.Assert(err, qt.IsNil)
	id := operatorID(c, fs)
	hash := seedSession(c, fs, id)

	_, err = svc.DisableMFA(context.Background(), sessionsOperatorEmail)

	c.Assert(err, qt.IsNil)
	c.Assert(sessionRevoked(c, fs, hash), qt.IsTrue)
	c.Assert(operatorStamped(c, blacklist, id), qt.IsTrue)
}

func TestSetupMFA_ForcedOverAnEnrollmentEndsTheOperatorsSessions(t *testing.T) {
	c := qt.New(t)
	fs := setupMemoryAsPostgres(c)
	svc := newService(c)
	blacklist := services.NewInMemoryTokenBlacklister()
	svc.SetTokenBlacklist(blacklist, time.Hour)
	seedOperator(c, svc, sessionsOperatorEmail)
	mfa := newMFAService(c)
	_, err := svc.SetupMFA(context.Background(), mfa, backoffice.MFASetupRequest{Email: sessionsOperatorEmail})
	c.Assert(err, qt.IsNil)
	id := operatorID(c, fs)
	hash := seedSession(c, fs, id)

	result, err := svc.SetupMFA(context.Background(), mfa, backoffice.MFASetupRequest{Email: sessionsOperatorEmail, Force: true})

	c.Assert(err, qt.IsNil)
	c.Assert(result.Replaced, qt.IsTrue)
	c.Assert(sessionRevoked(c, fs, hash), qt.IsTrue)
	c.Assert(operatorStamped(c, blacklist, id), qt.IsTrue)
}

func TestSetupMFA_FirstEnrollmentKeepsTheOperatorsSessions(t *testing.T) {
	c := qt.New(t)
	fs := setupMemoryAsPostgres(c)
	svc := newService(c)
	blacklist := services.NewInMemoryTokenBlacklister()
	svc.SetTokenBlacklist(blacklist, time.Hour)
	seedOperator(c, svc, sessionsOperatorEmail)
	id := operatorID(c, fs)
	hash := seedSession(c, fs, id)

	result, err := svc.SetupMFA(context.Background(), newMFAService(c), backoffice.MFASetupRequest{Email: sessionsOperatorEmail, Force: true})

	c.Assert(err, qt.IsNil)
	c.Assert(result.Replaced, qt.IsFalse)
	c.Assert(sessionRevoked(c, fs, hash), qt.IsFalse)
	c.Assert(operatorStamped(c, blacklist, id), qt.IsFalse)
}
