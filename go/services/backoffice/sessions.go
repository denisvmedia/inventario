package backoffice

import (
	"context"
	"errors"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/services"
)

// SetTokenBlacklist wires the access-token blacklist the server checks, so
// the sessions the service ends are stamped in it as the server stamps them
// (services.BackofficeBlacklistKey), and the access tokens issued before the
// stamp are refused at once. ttl is how long the stamp lasts and must
// outlast an access token. Without a blacklist (the CLI when the server
// keeps its blacklist in its own memory) the refresh tokens are revoked and
// an access token the operator holds works until it expires.
func (s *Service) SetTokenBlacklist(blacklist services.TokenBlacklister, ttl time.Duration) {
	s.blacklist = blacklist
	s.blacklistTTL = ttl
}

// endOperatorSessions ends every back-office session of the operator: it
// revokes their refresh tokens and then, with a blacklist, stamps them.
func (s *Service) endOperatorSessions(ctx context.Context, operatorID string) error {
	var errs []error
	if s.factorySet.BackofficeRefreshTokenRegistry != nil {
		if err := s.factorySet.BackofficeRefreshTokenRegistry.RevokeByBackofficeUserID(ctx, operatorID); err != nil {
			errs = append(errs, errxtrace.Wrap("failed to revoke refresh tokens", err, errx.Attrs("admin_id", operatorID)))
		}
	}
	if s.blacklist != nil {
		if err := s.blacklist.BlacklistUserTokens(ctx, services.BackofficeBlacklistKey(operatorID), s.blacklistTTL); err != nil {
			errs = append(errs, errxtrace.Wrap("failed to blacklist access tokens", err, errx.Attrs("admin_id", operatorID)))
		}
	}
	return errors.Join(errs...)
}
