// Package tokenblacklist connects a command that ends users' sessions to the
// access-token blacklist the server checks, so the access tokens those users
// hold are refused at once, as when an administrator ends the sessions in the
// back office.
//
// Only a blacklist in Redis can be reached: without
// --token-blacklist-redis-url the server keeps its blacklist in its own
// memory, and a command ends the sessions without refusing the access tokens,
// which then work until they expire. A configured blacklist that does not
// answer does not stop the command: it makes its change and ends the
// sessions as it does without one, then fails with ErrUnreachable.
package tokenblacklist

import (
	"context"
	"errors"
	"fmt"
	"io"
	"strings"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/redis/go-redis/v9"
	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/internal/redisurl"
	"go.5x5.cz/inventario/services"
)

// ErrUnreachable is returned by Connect when the configured blacklist cannot
// be used, and by the commands that went ahead without it (NotStamped).
var ErrUnreachable = errx.NewSentinel("the token blacklist cannot be reached; check --token-blacklist-redis-url, INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL or run.token_blacklist_redis_url")

// NotStampedNote is what a command prints after it ended a user's sessions
// without a blacklist to stamp.
const NotStampedNote = "Without a shared token blacklist (--token-blacklist-redis-url), an access token the user already holds works until it expires: at most 15 minutes, 30 for an administrator's impersonation session."

// OperatorNotStampedNote is what a command prints after it ended a
// back-office operator's sessions without a blacklist to stamp.
const OperatorNotStampedNote = "Without a shared token blacklist (--token-blacklist-redis-url), a back-office access token the user already holds works until it expires: at most 15 minutes."

// pingTimeout bounds the check that the blacklist answers.
const pingTimeout = 5 * time.Second

// MaxClockSkew is how far the clock of the command's host may be from the
// clock of the blacklist's Redis before Connect warns.
const MaxClockSkew = time.Second

// Config names the blacklist the server uses. It is read from the server's
// own settings: the key run.token_blacklist_redis_url of the config file or
// INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL.
type Config struct {
	RedisURL string `yaml:"token_blacklist_redis_url" env:"TOKEN_BLACKLIST_REDIS_URL" env-default:""`
}

// ReadConfig fills cfg from the server's settings, for a command's
// constructor.
func ReadConfig(cfg *Config) {
	shared.TryReadSection("run", cfg)
}

// RegisterFlag adds --token-blacklist-redis-url to cmd, defaulting to the
// value ReadConfig read into cfg.
func RegisterFlag(cmd *cobra.Command, cfg *Config) {
	cmd.Flags().StringVar(&cfg.RedisURL, "token-blacklist-redis-url", cfg.RedisURL,
		"Redis URL of the server's token blacklist (defaults to the server's own setting); with it, the access tokens of the users whose sessions end are refused at once")
}

// Stamper is a service that ends sessions and stamps them in the blacklist
// wired into it: admin.Service for tenant users, backoffice.Service for
// back-office operators.
type Stamper interface {
	SetTokenBlacklist(blacklist services.TokenBlacklister, ttl time.Duration)
}

// Connect wires the blacklist cfg names into svc, so the sessions svc ends
// are stamped in it as the server stamps them. It reports false and changes
// nothing when cfg names no blacklist, or when the blacklist does not answer;
// then err wraps ErrUnreachable, and the command goes ahead without the
// blacklist and ends with NotStamped(err). closeFn closes the connection and
// is never nil.
//
// A stamp holds the time of this host's clock, and the server compares it
// with the issue time of each access token, taken from its own clock. Connect
// compares this host's clock with the clock of Redis, which is usually kept
// in sync with the servers', and writes a warning to stderr when they differ
// by more than MaxClockSkew. The blacklist is wired either way.
func Connect(ctx context.Context, cfg Config, svc Stamper, stderr io.Writer) (connected bool, closeFn func() error, err error) {
	noop := func() error { return nil }
	rawURL := strings.TrimSpace(cfg.RedisURL)
	if rawURL == "" {
		return false, noop, nil
	}
	opts, err := redisurl.Parse(rawURL)
	if err != nil {
		return false, noop, errxtrace.Wrap("invalid token blacklist URL", err, ErrUnreachable)
	}
	client := redis.NewClient(opts)
	pingCtx, cancel := context.WithTimeout(ctx, pingTimeout)
	defer cancel()
	if err := client.Ping(pingCtx).Err(); err != nil {
		return false, noop, errxtrace.Wrap("token blacklist", errors.Join(err, client.Close()), ErrUnreachable)
	}
	warnOnClockSkew(pingCtx, client, stderr)
	svc.SetTokenBlacklist(services.NewRedisTokenBlacklister(client), apiserver.SessionBlacklistTTL)
	return true, client.Close, nil
}

// warnOnClockSkew writes a warning to stderr when this host's clock and the
// clock of Redis differ by more than MaxClockSkew. A Redis that does not
// answer TIME gets no warning: the check is advisory.
func warnOnClockSkew(ctx context.Context, client *redis.Client, stderr io.Writer) {
	before := time.Now()
	redisNow, err := client.Time(ctx).Result()
	if err != nil {
		return
	}
	after := time.Now()
	local := before.Add(after.Sub(before) / 2)
	skew := redisNow.Sub(local)
	if skew.Abs() <= MaxClockSkew {
		return
	}
	direction := "behind"
	if skew < 0 {
		direction = "ahead of"
	}
	fmt.Fprintf(stderr, "Warning: the clock of this host is %s %s the clock of the token blacklist's Redis. "+
		"A stamp carries this host's time and the server compares it with the times in the access tokens it issued, "+
		"so an access token issued that close to the stamp can be refused although it is newer, or accepted although it is older. Synchronize the clocks (NTP).\n",
		skew.Abs().Round(100*time.Millisecond), direction)
}

// Unreachable is what a command prints when Connect returned err: the
// command goes ahead without the blacklist.
func Unreachable(err error) string {
	return "Warning: " + err.Error() + ". The sessions are ended without it."
}

// NotStamped is the error a command ends with after it made its change
// without the blacklist Connect could not reach.
func NotStamped(err error) error {
	return errxtrace.Wrap("the change was made and the sessions were ended, but the access tokens were not stamped in the token blacklist", err)
}
