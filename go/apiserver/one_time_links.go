package apiserver

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// oneTimeLinks is the store of one kind of one-time link sent by email
// (email verification, password reset, sign-in), with the accessors
// keepNewestLink needs.
type oneTimeLinks[T any] struct {
	kind      string // what the links are, for the logs
	list      func(ctx context.Context, userID string) ([]*T, error)
	delete    func(ctx context.Context, id string) error
	id        func(*T) string
	expiresAt func(*T) time.Time
}

// keepNewestLink deletes the links of the user except the one that expires
// last, ties broken by ID, and reports whether that one is createdID. It
// runs after the new link is stored, so when two requests for a link
// overlap, the one that runs last sees both links, and one link stays valid
// whatever the order. A link that lost is not sent. When the links cannot be
// read, the new one is kept and sent, and older ones stay valid.
func keepNewestLink[T any](ctx context.Context, links oneTimeLinks[T], userID, createdID string) bool {
	stored, err := links.list(ctx, userID)
	if err != nil {
		slog.WarnContext(ctx, "Failed to read the links to replace", "kind", links.kind, "user_id", userID, "error", err)
		return true
	}
	var newest *T
	for _, link := range stored {
		if newest == nil || links.expiresAt(link).After(links.expiresAt(newest)) ||
			(links.expiresAt(link).Equal(links.expiresAt(newest)) && links.id(link) > links.id(newest)) {
			newest = link
		}
	}
	if newest == nil {
		// Another request deleted the new link already.
		return false
	}
	for _, link := range stored {
		if links.id(link) == links.id(newest) {
			continue
		}
		if err := links.delete(ctx, links.id(link)); err != nil && !errors.Is(err, registry.ErrNotFound) {
			slog.WarnContext(ctx, "Failed to delete an old link", "kind", links.kind, "link_id", links.id(link), "user_id", userID, "error", err)
		}
	}
	return links.id(newest) == createdID
}

func verificationLinks(r registry.EmailVerificationRegistry) oneTimeLinks[models.EmailVerification] {
	return oneTimeLinks[models.EmailVerification]{
		kind:      "email verification",
		list:      r.GetByUserID,
		delete:    r.Delete,
		id:        func(l *models.EmailVerification) string { return l.ID },
		expiresAt: func(l *models.EmailVerification) time.Time { return l.ExpiresAt },
	}
}

func passwordResetLinks(r registry.PasswordResetRegistry) oneTimeLinks[models.PasswordReset] {
	return oneTimeLinks[models.PasswordReset]{
		kind:      "password reset",
		list:      r.GetByUserID,
		delete:    r.Delete,
		id:        func(l *models.PasswordReset) string { return l.ID },
		expiresAt: func(l *models.PasswordReset) time.Time { return l.ExpiresAt },
	}
}

func magicLinks(r registry.MagicLinkTokenRegistry) oneTimeLinks[models.MagicLinkToken] {
	return oneTimeLinks[models.MagicLinkToken]{
		kind:      "sign-in link",
		list:      r.GetByUserID,
		delete:    r.Delete,
		id:        func(l *models.MagicLinkToken) string { return l.ID },
		expiresAt: func(l *models.MagicLinkToken) time.Time { return l.ExpiresAt },
	}
}
