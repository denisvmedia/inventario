package appctx

import "context"

// clientIPKey carries the address of the client a request comes from, as the
// HTTP edge resolved it from the TCP peer and the trusted proxies' forwarding
// headers. Every per-address rate limit, the audit log and the session and
// sign-in records read it from here, so they all agree on who the client is,
// and the audit service needs no import of the HTTP layer to know it.
const clientIPKey contextKey = "clientIP"

// WithClientIP returns a context carrying the request's client address. An
// empty address is ignored, so a reader falls back to the TCP peer.
func WithClientIP(ctx context.Context, ip string) context.Context {
	if ip == "" {
		return ctx
	}
	return context.WithValue(ctx, clientIPKey, ip)
}

// ClientIPFromContext returns the client address set by WithClientIP, or ""
// when none is set: off the HTTP path, or for a request that did not pass
// through the middleware that resolves it.
func ClientIPFromContext(ctx context.Context) string {
	if ip, ok := ctx.Value(clientIPKey).(string); ok {
		return ip
	}
	return ""
}
