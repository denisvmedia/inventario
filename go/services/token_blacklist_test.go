package services_test

import (
	"context"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	qt "github.com/frankban/quicktest"
	"github.com/redis/go-redis/v9"

	"go.5x5.cz/inventario/services"
)

// blacklisters returns one blacklist of each kind that keeps entries.
func blacklisters(t *testing.T) map[string]services.TokenBlacklister {
	t.Helper()
	mr := miniredis.RunT(t)
	client := redis.NewClient(&redis.Options{Addr: mr.Addr()})
	t.Cleanup(func() { _ = client.Close() })
	memory := services.NewInMemoryTokenBlacklister()
	t.Cleanup(memory.Stop)
	return map[string]services.TokenBlacklister{
		"redis":  services.NewRedisTokenBlacklister(client),
		"memory": memory,
	}
}

func TestBlacklistTokenIfAbsent_AddsATokenOnce(t *testing.T) {
	for name, blacklist := range blacklisters(t) {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()
			expiresAt := time.Now().Add(time.Minute)

			added, err := blacklist.BlacklistTokenIfAbsent(ctx, "challenge-1", expiresAt)
			c.Assert(err, qt.IsNil)
			c.Assert(added, qt.IsTrue)
			listed, err := blacklist.IsBlacklisted(ctx, "challenge-1")
			c.Assert(err, qt.IsNil)
			c.Assert(listed, qt.IsTrue)

			added, err = blacklist.BlacklistTokenIfAbsent(ctx, "challenge-1", expiresAt)
			c.Assert(err, qt.IsNil)
			c.Assert(added, qt.IsFalse)
		})
	}
}

func TestBlacklistTokenIfAbsent_DoesNotAddATokenOnTheList(t *testing.T) {
	for name, blacklist := range blacklisters(t) {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()
			c.Assert(blacklist.BlacklistToken(ctx, "challenge-1", time.Now().Add(time.Minute)), qt.IsNil)

			added, err := blacklist.BlacklistTokenIfAbsent(ctx, "challenge-1", time.Now().Add(time.Minute))

			c.Assert(err, qt.IsNil)
			c.Assert(added, qt.IsFalse)
		})
	}
}

func TestBlacklistTokenIfAbsent_DoesNotAddAnExpiredToken(t *testing.T) {
	for name, blacklist := range blacklisters(t) {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()

			added, err := blacklist.BlacklistTokenIfAbsent(ctx, "challenge-1", time.Now().Add(-time.Second))

			c.Assert(err, qt.IsNil)
			c.Assert(added, qt.IsFalse)
			listed, err := blacklist.IsBlacklisted(ctx, "challenge-1")
			c.Assert(err, qt.IsNil)
			c.Assert(listed, qt.IsFalse)
		})
	}
}

func TestBlacklistTokenIfAbsent_OneOfConcurrentCallsAdds(t *testing.T) {
	for name, blacklist := range blacklisters(t) {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()
			expiresAt := time.Now().Add(time.Minute)
			var (
				wg    sync.WaitGroup
				added atomic.Int32
				fails atomic.Int32
			)
			for range 16 {
				wg.Go(func() {
					ok, err := blacklist.BlacklistTokenIfAbsent(ctx, "challenge-1", expiresAt)
					if err != nil {
						fails.Add(1)
					}
					if ok {
						added.Add(1)
					}
				})
			}
			wg.Wait()

			c.Assert(fails.Load(), qt.Equals, int32(0))
			c.Assert(added.Load(), qt.Equals, int32(1))
		})
	}
}
