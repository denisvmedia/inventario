package postgres_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/postgres"
)

// TestRefreshTokenRegistryPostgres_GetByTokenHash_ReturnsRevokedRow pins the
// property the #967 reuse-detection handler depends on: GetByTokenHash returns
// a row even after it has been revoked (it does NOT filter on
// revoked_at IS NULL). Without this, a replayed-after-rotation cookie would
// surface as ErrNotFound and the theft cascade could never fire. Exercised in
// service mode (RLS-bypass) because /auth/refresh resolves the row in service
// mode.
func TestRefreshTokenRegistryPostgres_GetByTokenHash_ReturnsRevokedRow(t *testing.T) {
	c := qt.New(t)

	set, _ := setupTestRegistrySet(t)
	user := getTestUser(c, set)

	dsn := skipIfNoPostgreSQL(t)
	pool, err := getOrCreatePool(dsn)
	c.Assert(err, qt.IsNil)
	dbx := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
	fs := postgres.NewFactorySet(dbx)
	serviceSet := fs.CreateServiceRegistrySet()
	r := serviceSet.RefreshTokenRegistry

	ctx := context.Background()
	_, hash, err := models.GenerateRefreshToken()
	c.Assert(err, qt.IsNil)

	created, err := r.Create(ctx, models.RefreshToken{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{
			TenantID: user.TenantID,
			UserID:   user.ID,
		},
		TokenHash: hash,
		ExpiresAt: time.Now().Add(30 * 24 * time.Hour),
	})
	c.Assert(err, qt.IsNil)
	c.Assert(created.RevokedAt, qt.IsNil)

	// Revoke the row.
	err = r.RevokeByID(ctx, user.ID, created.ID)
	c.Assert(err, qt.IsNil)

	// GetByTokenHash must still return the row, now carrying RevokedAt — the
	// in-handler theft discriminator.
	got, err := r.GetByTokenHash(ctx, hash)
	c.Assert(err, qt.IsNil)
	c.Assert(got.ID, qt.Equals, created.ID)
	c.Assert(got.RevokedAt, qt.IsNotNil)
}

// TestRefreshTokenRegistryPostgres_ListActiveByUserID lists a user's active
// sessions: most recently used first, never-used ones last. A revoked token,
// an expired token and another user's token are left out, and every token
// must equal the stored row field by field.
func TestRefreshTokenRegistryPostgres_ListActiveByUserID(t *testing.T) {
	c := qt.New(t)

	set, _ := setupTestRegistrySet(t)
	user := getTestUser(c, set)
	fs := testFactorySet(t)
	other := mustCreateUser(c, context.Background(), fs, user.TenantID, "other-sessions@test-org.com")
	r := fs.CreateServiceRegistrySet().RefreshTokenRegistry
	ctx := context.Background()

	now := time.Now().UTC()
	create := func(userID, ip, userAgent string, expiresAt time.Time, lastUsedAt *time.Time) *models.RefreshToken {
		c.Helper()
		_, hash, err := models.GenerateRefreshToken()
		c.Assert(err, qt.IsNil)
		created, err := r.Create(ctx, models.RefreshToken{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: user.TenantID, UserID: userID},
			TokenHash:               hash,
			ExpiresAt:               expiresAt,
			LastUsedAt:              lastUsedAt,
			IPAddress:               ip,
			UserAgent:               userAgent,
		})
		c.Assert(err, qt.IsNil)
		got, err := r.Get(ctx, created.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(got.TenantID, qt.Equals, user.TenantID)
		c.Assert(got.UserID, qt.Equals, userID)
		c.Assert(got.TokenHash, qt.Equals, hash)
		c.Assert(got.ExpiresAt, qt.DeepEquals, models.DBTime(expiresAt))
		c.Assert(got.LastUsedAt, qt.DeepEquals, lastUsedAtAsStored(lastUsedAt))
		c.Assert(got.IPAddress, qt.Equals, ip)
		c.Assert(got.UserAgent, qt.Equals, userAgent)
		c.Assert(got.RevokedAt, qt.IsNil)
		return got
	}

	usedEarlier := create(user.ID, "203.0.113.7", "Firefox on Linux", now.Add(10*24*time.Hour), new(now.Add(-2*time.Hour)))
	usedLater := create(user.ID, "198.51.100.23", "Safari on iPhone", now.Add(20*24*time.Hour), new(now.Add(-time.Hour)))
	neverUsed := create(user.ID, "192.0.2.44", "curl", now.Add(30*24*time.Hour), nil)
	revoked := create(user.ID, "192.0.2.45", "revoked browser", now.Add(40*24*time.Hour), new(now.Add(-time.Minute)))
	c.Assert(r.RevokeByID(ctx, user.ID, revoked.ID), qt.IsNil)
	create(user.ID, "192.0.2.46", "expired browser", now.Add(-time.Hour), new(now.Add(-3*time.Hour)))
	create(other.ID, "192.0.2.47", "other user's browser", now.Add(50*24*time.Hour), new(now.Add(-30*time.Minute)))

	got, err := r.ListActiveByUserID(ctx, user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got, qt.DeepEquals, []*models.RefreshToken{usedLater, usedEarlier, neverUsed})
}

// lastUsedAtAsStored is t as the last_used_at column returns it.
func lastUsedAtAsStored(t *time.Time) *time.Time {
	if t == nil {
		return nil
	}
	return new(models.DBTime(*t))
}
