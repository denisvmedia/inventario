package apiserver

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/internal/metrics"
	"go.5x5.cz/inventario/services"
)

// The per-address limiters below count rateLimitKey(clientIP(r)): the client
// address ClientIPMiddleware resolved at the root of the router, which honors
// X-Forwarded-For and X-Real-IP only from a configured trusted proxy, so a
// forged header cannot move a bucket. An IPv6 client is counted by its /64, so
// rotating addresses inside it does not reset the budget. The ip they log is
// the full client address, the one the audit log records.

// GlobalRateLimitMiddleware enforces API-wide per-IP rate limiting.
// It sets X-RateLimit-* headers on all responses for observability.
func GlobalRateLimitMiddleware(limiter services.GlobalRateLimiter) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if limiter == nil {
				next.ServeHTTP(w, r)
				return
			}

			ip := clientIP(r)
			res, err := limiter.Check(r.Context(), rateLimitKey(ip))
			if err != nil {
				// Fail-open: do not make API unavailable due to limiter backend outages.
				slog.ErrorContext(r.Context(), "Global rate limiter error", "error", err, "ip", ip)
				next.ServeHTTP(w, r)
				return
			}

			w.Header().Set("X-RateLimit-Limit", fmt.Sprintf("%d", res.Limit))
			w.Header().Set("X-RateLimit-Remaining", fmt.Sprintf("%d", res.Remaining))
			w.Header().Set("X-RateLimit-Reset", fmt.Sprintf("%d", res.ResetAt.Unix()))

			if !res.Allowed {
				retryAfter := max(int(time.Until(res.ResetAt).Seconds()), 0)
				w.Header().Set("Retry-After", fmt.Sprintf("%d", retryAfter))
				metrics.RecordRateLimitRejection(metrics.RateLimitScopeGlobal)
				slog.WarnContext(r.Context(), "Global rate limit exceeded", "ip", ip, "path", r.URL.Path, "method", r.Method, "retry_after_seconds", retryAfter)
				http.Error(w, "Rate limit exceeded. Please try again later.", http.StatusTooManyRequests)
				return
			}

			next.ServeHTTP(w, r)
		})
	}
}

// AuthLoginRateLimitMiddleware enforces per-IP rate limiting on the login endpoint.
// It sets X-RateLimit-* headers on all responses for observability.
func AuthLoginRateLimitMiddleware(limiter services.AuthRateLimiter) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if limiter == nil {
				next.ServeHTTP(w, r)
				return
			}
			ip := clientIP(r)
			res, err := limiter.CheckLoginAttempt(r.Context(), rateLimitKey(ip))
			if err != nil {
				// Fail-open: do not make auth unavailable due to limiter backend outages.
				slog.ErrorContext(r.Context(), "Auth rate limiter error", "error", err, "ip", ip)
				next.ServeHTTP(w, r)
				return
			}

			w.Header().Set("X-RateLimit-Limit", fmt.Sprintf("%d", res.Limit))
			w.Header().Set("X-RateLimit-Remaining", fmt.Sprintf("%d", res.Remaining))
			w.Header().Set("X-RateLimit-Reset", fmt.Sprintf("%d", res.ResetAt.Unix()))

			if !res.Allowed {
				retryAfter := max(int(time.Until(res.ResetAt).Seconds()), 0)
				w.Header().Set("Retry-After", fmt.Sprintf("%d", retryAfter))
				slog.WarnContext(r.Context(), "Login rate limit exceeded", "ip", ip, "retry_after_seconds", retryAfter)
				http.Error(w, "Rate limit exceeded. Please try again later.", http.StatusTooManyRequests)
				return
			}

			next.ServeHTTP(w, r)
		})
	}
}

// AuthRefreshRateLimitMiddleware enforces per-IP rate limiting on the
// /auth/refresh endpoint (#967). It deliberately uses a dedicated, generous
// refresh budget (CheckRefreshAttempt) rather than the tight login budget:
// /auth/refresh is hit periodically and concurrently by every open tab, so
// the login limit would lock out honest multi-tab sessions. Keying is
// rateLimitKey(clientIP), identical to AuthLoginRateLimitMiddleware. Fails open on
// a limiter backend error, consistent with the other limiters here; the real
// theft defences are refresh-token rotation and reuse detection (#967 H2/H4).
func AuthRefreshRateLimitMiddleware(limiter services.AuthRateLimiter) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if limiter == nil {
				next.ServeHTTP(w, r)
				return
			}
			ip := clientIP(r)
			res, err := limiter.CheckRefreshAttempt(r.Context(), rateLimitKey(ip))
			if err != nil {
				// Fail-open: do not make refresh unavailable due to limiter backend outages.
				slog.ErrorContext(r.Context(), "Auth refresh rate limiter error", "error", err, "ip", ip)
				next.ServeHTTP(w, r)
				return
			}

			w.Header().Set("X-RateLimit-Limit", fmt.Sprintf("%d", res.Limit))
			w.Header().Set("X-RateLimit-Remaining", fmt.Sprintf("%d", res.Remaining))
			w.Header().Set("X-RateLimit-Reset", fmt.Sprintf("%d", res.ResetAt.Unix()))

			if !res.Allowed {
				retryAfter := max(int(time.Until(res.ResetAt).Seconds()), 0)
				w.Header().Set("Retry-After", fmt.Sprintf("%d", retryAfter))
				slog.WarnContext(r.Context(), "Refresh rate limit exceeded", "ip", ip, "retry_after_seconds", retryAfter)
				http.Error(w, "Rate limit exceeded. Please try again later.", http.StatusTooManyRequests)
				return
			}

			next.ServeHTTP(w, r)
		})
	}
}

// RegistrationRateLimitMiddleware enforces per-IP rate limiting on registration endpoints.
func RegistrationRateLimitMiddleware(limiter services.AuthRateLimiter) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if limiter == nil {
				next.ServeHTTP(w, r)
				return
			}
			ip := clientIP(r)
			res, err := limiter.CheckRegistrationAttempt(r.Context(), rateLimitKey(ip))
			if err != nil {
				slog.ErrorContext(r.Context(), "Registration rate limiter error", "error", err, "ip", ip)
				next.ServeHTTP(w, r)
				return
			}
			w.Header().Set("X-RateLimit-Limit", fmt.Sprintf("%d", res.Limit))
			w.Header().Set("X-RateLimit-Remaining", fmt.Sprintf("%d", res.Remaining))
			w.Header().Set("X-RateLimit-Reset", fmt.Sprintf("%d", res.ResetAt.Unix()))
			if !res.Allowed {
				retryAfter := max(int(time.Until(res.ResetAt).Seconds()), 0)
				w.Header().Set("Retry-After", fmt.Sprintf("%d", retryAfter))
				slog.WarnContext(r.Context(), "Registration rate limit exceeded", "ip", ip, "retry_after_seconds", retryAfter)
				http.Error(w, "Rate limit exceeded. Please try again later.", http.StatusTooManyRequests)
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}

// FeedbackRateLimitMiddleware enforces per-user rate limiting on the
// POST /feedback endpoint (#1387). The user is read from the request
// context — this middleware must therefore sit AFTER JWTMiddleware /
// RLSContextMiddleware in the chain so appctx.UserFromContext returns
// a non-nil principal.
//
// On rate-limiter backend error the middleware fails open (matches the
// other rate limiters in this package); the operator still sees the
// error in the structured log.
func FeedbackRateLimitMiddleware(limiter services.AuthRateLimiter) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if limiter == nil {
				next.ServeHTTP(w, r)
				return
			}
			user := appctx.UserFromContext(r.Context())
			if user == nil || user.ID == "" {
				// No user context — JWT middleware should have already
				// rejected the request with 401; if we get here, the
				// safe default is to let the handler enforce auth and
				// return its own 401.
				next.ServeHTTP(w, r)
				return
			}
			res, err := limiter.CheckFeedbackAttempt(r.Context(), user.ID)
			if err != nil {
				slog.ErrorContext(r.Context(), "Feedback rate limiter error", "error", err, "user_id", user.ID)
				next.ServeHTTP(w, r)
				return
			}
			w.Header().Set("X-RateLimit-Limit", fmt.Sprintf("%d", res.Limit))
			w.Header().Set("X-RateLimit-Remaining", fmt.Sprintf("%d", res.Remaining))
			w.Header().Set("X-RateLimit-Reset", fmt.Sprintf("%d", res.ResetAt.Unix()))
			if !res.Allowed {
				retryAfter := max(int(time.Until(res.ResetAt).Seconds()), 0)
				w.Header().Set("Retry-After", fmt.Sprintf("%d", retryAfter))
				slog.WarnContext(r.Context(), "Feedback rate limit exceeded", "user_id", user.ID, "retry_after_seconds", retryAfter)
				http.Error(w, "Rate limit exceeded. Please try again later.", http.StatusTooManyRequests)
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}

// PasswordResetRateLimitMiddleware enforces per-email rate limiting on the forgot-password endpoint.
// The email is extracted from the request body and used as the rate-limit key.
// Because we must read the body to extract the email, this middleware reconstructs
// r.Body so the downstream handler can still decode it.
func PasswordResetRateLimitMiddleware(limiter services.AuthRateLimiter) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if limiter == nil {
				next.ServeHTTP(w, r)
				return
			}

			// Limit body size before reading to prevent DoS via large payloads.
			// io.LimitReader is used instead of http.MaxBytesReader so the middleware
			// has sole control over the response: LimitReader never writes to the
			// ResponseWriter, eliminating any risk of a double-write on oversized payloads.
			const maxBodyBytes = 4096
			bodyBytes, err := io.ReadAll(io.LimitReader(r.Body, maxBodyBytes+1))
			_ = r.Body.Close()
			if err != nil {
				// Read error: let the handler deal with it.
				r.Body = io.NopCloser(bytes.NewReader(bodyBytes))
				next.ServeHTTP(w, r)
				return
			}
			if int64(len(bodyBytes)) > maxBodyBytes {
				// Body exceeded the limit; we control the 413 here exclusively.
				http.Error(w, "Request body too large", http.StatusRequestEntityTooLarge)
				return
			}
			if len(bodyBytes) == 0 {
				// Empty body: let the handler return 400.
				r.Body = io.NopCloser(bytes.NewReader(bodyBytes))
				next.ServeHTTP(w, r)
				return
			}
			// Restore body for the downstream handler.
			r.Body = io.NopCloser(bytes.NewReader(bodyBytes))

			// Extract the email without consuming the body permanently.
			var peek struct {
				Email string `json:"email"`
			}
			_ = json.Unmarshal(bodyBytes, &peek)

			email := strings.ToLower(strings.TrimSpace(peek.Email))
			if email == "" {
				// Let the handler return 400.
				next.ServeHTTP(w, r)
				return
			}

			res, err := limiter.CheckPasswordResetAttempt(r.Context(), email)
			if err != nil {
				slog.ErrorContext(r.Context(), "Password-reset rate limiter error", "error", err, "email", email)
				next.ServeHTTP(w, r)
				return
			}
			w.Header().Set("X-RateLimit-Limit", fmt.Sprintf("%d", res.Limit))
			w.Header().Set("X-RateLimit-Remaining", fmt.Sprintf("%d", res.Remaining))
			w.Header().Set("X-RateLimit-Reset", fmt.Sprintf("%d", res.ResetAt.Unix()))
			if !res.Allowed {
				retryAfter := max(int(time.Until(res.ResetAt).Seconds()), 0)
				w.Header().Set("Retry-After", fmt.Sprintf("%d", retryAfter))
				slog.WarnContext(r.Context(), "Password-reset rate limit exceeded", "ip", clientIP(r), "retry_after_seconds", retryAfter)
				http.Error(w, "Rate limit exceeded. Please try again later.", http.StatusTooManyRequests)
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}

// MagicLinkRequestRateLimitMiddleware enforces per-email rate limiting on the
// magic-link request endpoint. The email is extracted from the request body and
// used as the rate-limit key. Like PasswordResetRateLimitMiddleware, it must read
// the body to extract the email, so it reconstructs r.Body for the downstream
// handler.
func MagicLinkRequestRateLimitMiddleware(limiter services.AuthRateLimiter) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if limiter == nil {
				next.ServeHTTP(w, r)
				return
			}

			// Limit body size before reading to prevent DoS via large payloads.
			// io.LimitReader is used instead of http.MaxBytesReader so the middleware
			// has sole control over the response: LimitReader never writes to the
			// ResponseWriter, eliminating any risk of a double-write on oversized payloads.
			const maxBodyBytes = 4096
			bodyBytes, err := io.ReadAll(io.LimitReader(r.Body, maxBodyBytes+1))
			_ = r.Body.Close()
			if err != nil {
				// Read error: let the handler deal with it.
				r.Body = io.NopCloser(bytes.NewReader(bodyBytes))
				next.ServeHTTP(w, r)
				return
			}
			if int64(len(bodyBytes)) > maxBodyBytes {
				// Body exceeded the limit; we control the 413 here exclusively.
				http.Error(w, "Request body too large", http.StatusRequestEntityTooLarge)
				return
			}
			if len(bodyBytes) == 0 {
				// Empty body: let the handler return 400.
				r.Body = io.NopCloser(bytes.NewReader(bodyBytes))
				next.ServeHTTP(w, r)
				return
			}
			// Restore body for the downstream handler.
			r.Body = io.NopCloser(bytes.NewReader(bodyBytes))

			// Extract the email without consuming the body permanently.
			var peek struct {
				Email string `json:"email"`
			}
			_ = json.Unmarshal(bodyBytes, &peek)

			email := strings.ToLower(strings.TrimSpace(peek.Email))
			if email == "" {
				// Let the handler return 400.
				next.ServeHTTP(w, r)
				return
			}

			res, err := limiter.CheckMagicLinkAttempt(r.Context(), email)
			if err != nil {
				slog.ErrorContext(r.Context(), "Magic-link rate limiter error", "error", err, "email", email)
				next.ServeHTTP(w, r)
				return
			}
			w.Header().Set("X-RateLimit-Limit", fmt.Sprintf("%d", res.Limit))
			w.Header().Set("X-RateLimit-Remaining", fmt.Sprintf("%d", res.Remaining))
			w.Header().Set("X-RateLimit-Reset", fmt.Sprintf("%d", res.ResetAt.Unix()))
			if !res.Allowed {
				retryAfter := max(int(time.Until(res.ResetAt).Seconds()), 0)
				w.Header().Set("Retry-After", fmt.Sprintf("%d", retryAfter))
				slog.WarnContext(r.Context(), "Magic-link rate limit exceeded", "ip", clientIP(r), "retry_after_seconds", retryAfter)
				http.Error(w, "Rate limit exceeded. Please try again later.", http.StatusTooManyRequests)
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}

// PublicScanRateLimitMiddleware throttles the unauthenticated public AI
// photo-scan endpoint (#1988). Unlike the auth limiters above, it applies
// TWO checks in sequence:
//
//  1. A single deployment-wide daily cap (CheckPublicScanGlobalCap). This
//     is checked FIRST so a burst that has already exhausted the global
//     budget is rejected before it can consume per-IP allowances — and so
//     a botnet spreading requests across many IPs still hits one shared
//     ceiling that bounds total vendor spend.
//  2. A per-IP sliding window (CheckPublicScanAttempt), keyed on
//     rateLimitKey(clientIP) so a forged X-Forwarded-For can't move the
//     bucket.
//
// On either rejection it returns 429 + Retry-After. Consistent with every
// other limiter in this package, it fails open on a backend error: the
// feature flag + the per-call spend caps are the load-bearing guards, and
// a limiter outage must not take the endpoint down hard.
func PublicScanRateLimitMiddleware(limiter services.AuthRateLimiter) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if limiter == nil {
				next.ServeHTTP(w, r)
				return
			}

			// 1) Global daily cap. Fail-open on backend error.
			globalRes, err := limiter.CheckPublicScanGlobalCap(r.Context())
			if err != nil {
				slog.ErrorContext(r.Context(), "Public-scan global rate limiter error", "error", err)
			} else if !globalRes.Allowed {
				retryAfter := max(int(time.Until(globalRes.ResetAt).Seconds()), 0)
				w.Header().Set("Retry-After", fmt.Sprintf("%d", retryAfter))
				slog.WarnContext(r.Context(), "Public-scan global daily cap exceeded", "retry_after_seconds", retryAfter)
				http.Error(w, "Rate limit exceeded. Please try again later.", http.StatusTooManyRequests)
				return
			}

			// 2) Per-IP sliding window, keyed on the resolved client address.
			ip := clientIP(r)
			res, err := limiter.CheckPublicScanAttempt(r.Context(), rateLimitKey(ip))
			if err != nil {
				slog.ErrorContext(r.Context(), "Public-scan rate limiter error", "error", err, "ip", ip)
				next.ServeHTTP(w, r)
				return
			}
			w.Header().Set("X-RateLimit-Limit", fmt.Sprintf("%d", res.Limit))
			w.Header().Set("X-RateLimit-Remaining", fmt.Sprintf("%d", res.Remaining))
			w.Header().Set("X-RateLimit-Reset", fmt.Sprintf("%d", res.ResetAt.Unix()))
			if !res.Allowed {
				retryAfter := max(int(time.Until(res.ResetAt).Seconds()), 0)
				w.Header().Set("Retry-After", fmt.Sprintf("%d", retryAfter))
				slog.WarnContext(r.Context(), "Public-scan per-IP rate limit exceeded", "ip", ip, "retry_after_seconds", retryAfter)
				http.Error(w, "Rate limit exceeded. Please try again later.", http.StatusTooManyRequests)
				return
			}

			next.ServeHTTP(w, r)
		})
	}
}
