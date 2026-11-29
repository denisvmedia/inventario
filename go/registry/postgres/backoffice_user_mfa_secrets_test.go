package postgres_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// backofficeMFAFixture holds two back-office users' MFA rows, each as a read
// of it must return them: the timestamps truncated the way the column stores
// them.
type backofficeMFAFixture struct {
	reg  registry.BackofficeUserMFASecretRegistry
	a, b models.BackofficeUserMFASecret
}

func newBackofficeMFAFixture(t *testing.T) backofficeMFAFixture {
	t.Helper()
	c := qt.New(t)

	_, cleanup := setupTestRegistrySet(t)
	t.Cleanup(cleanup)
	pool, err := getOrCreatePool(skipIfNoPostgreSQL(t))
	c.Assert(err, qt.IsNil)
	fs := createRegistrySetFromPool(pool)
	ctx := context.Background()

	upsert := func(email string, secret models.BackofficeUserMFASecret) models.BackofficeUserMFASecret {
		bo, err := fs.BackofficeUserRegistry.Create(ctx, newTestBackofficeUser(email))
		c.Assert(err, qt.IsNil)
		secret.BackofficeUserID = bo.ID
		stored, err := fs.BackofficeUserMFASecretRegistry.Upsert(ctx, secret)
		c.Assert(err, qt.IsNil)

		want := *stored
		want.EnabledAt = new(models.DBTime(*secret.EnabledAt))
		want.LastUsedAt = new(models.DBTime(*secret.LastUsedAt))
		want.CreatedAt = models.DBTime(secret.CreatedAt)
		want.UpdatedAt = models.DBTime(stored.UpdatedAt)
		return want
	}

	return backofficeMFAFixture{
		reg: fs.BackofficeUserMFASecretRegistry,
		a: upsert("ops-a@example.com", models.BackofficeUserMFASecret{
			SecretEncrypted:   "v1:secret-of-operator-a",
			EnabledAt:         new(time.Date(2026, 2, 3, 4, 5, 6, 123456789, time.UTC)),
			BackupCodesHashed: models.ValuerSlice[string]{"hash-a1", "hash-a2", "hash-a3"},
			LastUsedAt:        new(time.Date(2026, 2, 4, 5, 6, 7, 234567891, time.UTC)),
			LastUsedStep:      59012345,
			CreatedAt:         time.Date(2026, 1, 2, 3, 4, 5, 345678912, time.UTC),
		}),
		b: upsert("ops-b@example.com", models.BackofficeUserMFASecret{
			SecretEncrypted:   "v1:secret-of-operator-b",
			EnabledAt:         new(time.Date(2025, 12, 11, 10, 9, 8, 456789123, time.UTC)),
			BackupCodesHashed: models.ValuerSlice[string]{"hash-b1", "hash-b2"},
			LastUsedAt:        new(time.Date(2025, 12, 12, 11, 10, 9, 567891234, time.UTC)),
			LastUsedStep:      58998877,
			CreatedAt:         time.Date(2025, 11, 10, 9, 8, 7, 678912345, time.UTC),
		}),
	}
}

// TestBackofficeUserMFASecretRegistryPostgres_Get reads each operator's row
// back and compares it field by field with what was stored, so a column
// scanned into the wrong field fails the test.
func TestBackofficeUserMFASecretRegistryPostgres_Get(t *testing.T) {
	c := qt.New(t)
	fx := newBackofficeMFAFixture(t)

	for _, want := range []models.BackofficeUserMFASecret{fx.a, fx.b} {
		got, err := fx.reg.Get(c.Context(), want.BackofficeUserID)
		c.Assert(err, qt.IsNil)
		c.Assert(*got, qt.DeepEquals, want)
	}
}

func TestBackofficeUserMFASecretRegistryPostgres_Get_NotFound(t *testing.T) {
	c := qt.New(t)
	fx := newBackofficeMFAFixture(t)

	got, err := fx.reg.Get(c.Context(), "no-such-operator")
	c.Assert(err, qt.ErrorIs, registry.ErrBackofficeMFASecretNotFound)
	c.Assert(got, qt.IsNil)
}

// TestBackofficeUserMFASecretRegistryPostgres_ConsumeBackupCodeAtomic consumes
// a backup code and checks the row the update leaves behind: the matched hash
// is gone, the others keep their order, the use is stamped, and the other
// operator's row is untouched. matchHash sees the stored hashes in order, up
// to the one that matches.
func TestBackofficeUserMFASecretRegistryPostgres_ConsumeBackupCodeAtomic(t *testing.T) {
	now := time.Date(2026, 5, 6, 7, 8, 9, 987654321, time.UTC)

	testCases := []struct {
		name      string
		code      string
		wantSeen  []string
		wantCodes models.ValuerSlice[string]
	}{
		{name: "middle code", code: "hash-a2", wantSeen: []string{"hash-a1", "hash-a2"}, wantCodes: models.ValuerSlice[string]{"hash-a1", "hash-a3"}},
		{name: "first code", code: "hash-a1", wantSeen: []string{"hash-a1"}, wantCodes: models.ValuerSlice[string]{"hash-a2", "hash-a3"}},
		{name: "last code", code: "hash-a3", wantSeen: []string{"hash-a1", "hash-a2", "hash-a3"}, wantCodes: models.ValuerSlice[string]{"hash-a1", "hash-a2"}},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			fx := newBackofficeMFAFixture(t)

			var seen []string
			consumed, err := fx.reg.ConsumeBackupCodeAtomic(c.Context(), fx.a.BackofficeUserID, now, func(hash string) bool {
				seen = append(seen, hash)
				return hash == tc.code
			})
			c.Assert(err, qt.IsNil)
			c.Assert(consumed, qt.IsTrue)
			c.Assert(seen, qt.DeepEquals, tc.wantSeen)

			want := fx.a
			want.BackupCodesHashed = tc.wantCodes
			want.LastUsedAt = new(models.DBTime(now))
			want.UpdatedAt = models.DBTime(now)
			gotA, err := fx.reg.Get(c.Context(), fx.a.BackofficeUserID)
			c.Assert(err, qt.IsNil)
			c.Assert(*gotA, qt.DeepEquals, want)

			gotB, err := fx.reg.Get(c.Context(), fx.b.BackofficeUserID)
			c.Assert(err, qt.IsNil)
			c.Assert(*gotB, qt.DeepEquals, fx.b)
		})
	}
}

// TestBackofficeUserMFASecretRegistryPostgres_ConsumeBackupCodeAtomic_NoMatch
// offers codes that are not among the operator's hashes: nothing is consumed
// and both rows stay as stored.
func TestBackofficeUserMFASecretRegistryPostgres_ConsumeBackupCodeAtomic_NoMatch(t *testing.T) {
	testCases := []struct {
		name string
		code string
	}{
		{name: "another operator's code", code: "hash-b1"},
		{name: "unknown code", code: "hash-zz"},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			fx := newBackofficeMFAFixture(t)

			var seen []string
			consumed, err := fx.reg.ConsumeBackupCodeAtomic(c.Context(), fx.a.BackofficeUserID, time.Now(), func(hash string) bool {
				seen = append(seen, hash)
				return hash == tc.code
			})
			c.Assert(err, qt.IsNil)
			c.Assert(consumed, qt.IsFalse)
			c.Assert(seen, qt.DeepEquals, []string{"hash-a1", "hash-a2", "hash-a3"})

			for _, want := range []models.BackofficeUserMFASecret{fx.a, fx.b} {
				got, err := fx.reg.Get(c.Context(), want.BackofficeUserID)
				c.Assert(err, qt.IsNil)
				c.Assert(*got, qt.DeepEquals, want)
			}
		})
	}
}

func TestBackofficeUserMFASecretRegistryPostgres_ConsumeBackupCodeAtomic_NotFound(t *testing.T) {
	c := qt.New(t)
	fx := newBackofficeMFAFixture(t)

	consumed, err := fx.reg.ConsumeBackupCodeAtomic(c.Context(), "no-such-operator", time.Now(), func(string) bool { return true })
	c.Assert(err, qt.ErrorIs, registry.ErrBackofficeMFASecretNotFound)
	c.Assert(consumed, qt.IsFalse)
}
