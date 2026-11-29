package apiserver

import (
	"context"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"slices"
	"strings"
	"sync"
	"sync/atomic"

	"go.5x5.cz/inventario/appctx"
)

// ParseTrustedProxyCIDRs parses a comma-separated list of trusted proxy CIDRs or IPs.
// Bare IPs are converted to /32 or /128 prefixes.
func ParseTrustedProxyCIDRs(raw string) ([]*net.IPNet, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return nil, nil
	}

	parts := strings.Split(raw, ",")
	nets := make([]*net.IPNet, 0, len(parts))
	seen := make(map[string]struct{}, len(parts))
	for _, part := range parts {
		value := strings.TrimSpace(part)
		if value == "" {
			continue
		}
		if strings.Contains(value, "/") {
			_, ipNet, err := net.ParseCIDR(value)
			if err != nil {
				return nil, fmt.Errorf("invalid trusted proxy CIDR %q: %w", value, err)
			}
			key := ipNet.String()
			if _, ok := seen[key]; ok {
				continue
			}
			seen[key] = struct{}{}
			nets = append(nets, ipNet)
			continue
		}

		ip := net.ParseIP(value)
		if ip == nil {
			return nil, fmt.Errorf("invalid trusted proxy IP %q", value)
		}
		var mask net.IPMask
		if ip.To4() != nil {
			ip = ip.To4()
			mask = net.CIDRMask(32, 32)
		} else {
			mask = net.CIDRMask(128, 128)
		}
		ipNet := &net.IPNet{IP: ip, Mask: mask}
		key := ipNet.String()
		if _, ok := seen[key]; ok {
			continue
		}
		seen[key] = struct{}{}
		nets = append(nets, ipNet)
	}

	return nets, nil
}

// TrustsEveryPeer reports whether nets contains a network that matches every
// IPv4 or every IPv6 address: 0.0.0.0/0, ::/0, or the IPv4-mapped
// ::ffff:0:0/96. Such a list lets every peer name any client in
// X-Forwarded-For, so any client can pick its rate-limit key and the address
// the audit log records; the server warns about it at startup.
func TrustsEveryPeer(nets []*net.IPNet) bool {
	for _, ipNet := range nets {
		if ipNet == nil {
			continue
		}
		mask := ipNet.Mask
		// net.IPNet.Contains matches an IPv4-mapped network against IPv4
		// addresses with the last 32 bits of its mask, so ::ffff:0:0/96 covers
		// all of IPv4 and ::ffff:0:0/120 covers a /24.
		if len(mask) == net.IPv6len && ipNet.IP.To4() != nil {
			mask = mask[net.IPv6len-net.IPv4len:]
		}
		if ones, bits := mask.Size(); bits > 0 && ones == 0 {
			return true
		}
	}
	return false
}

// ClientIPMiddleware decides once per request whether the TCP peer is a
// trusted proxy, and resolves from that decision who the client is and how it
// reached the server. The client address goes into the request context
// (appctx.WithClientIP). Every per-address rate limit reads it from there, and
// so do the limiters' log lines, the audit log and the IP recorded for sessions
// and sign-ins, so they all name the same client. The scheme and host go into
// the context too, where requestIsTLS, requestScheme and requestHost read them
// for the Secure cookie flag, HSTS and links back to the server. It belongs at
// the root of the router, ahead of everything that reads them.
//
// The client is the TCP peer unless the peer is in trustedProxyNets. For a
// trusted peer, X-Forwarded-For is read right to left: each proxy appends the
// address it received the request from, so the rightmost entries are written
// by the proxies and the leftmost by whoever sent the request first, which may
// be an attacker. Entries that are trusted proxies themselves are skipped, and
// the first one that is not is the client. When every entry is a trusted proxy,
// X-Real-IP is used if the proxy set one, and the peer otherwise. An entry that
// is not an address ends the walk at the peer, because nothing left of it can
// be vouched for.
//
// The scheme and host are what the connection says (r.TLS, r.Host), unless the
// peer is a trusted proxy: then the first entry of X-Forwarded-Proto and of
// X-Forwarded-Host decides. One exception keeps installations that have not
// set a trusted list working as they did: with an empty list,
// X-Forwarded-Proto: https from any peer still counts as HTTPS. Such a claim
// can only turn on the Secure cookie flag and HSTS for the response to the
// request that made it, and make the links built for that request https; a
// browser ignores HSTS and refuses a Secure cookie on a plain-HTTP connection.
// X-Forwarded-Proto: http and X-Forwarded-Host stay ignored, so they cannot
// downgrade a link or point it at another host.
//
// A peer outside trustedProxyNets keeps its own address whatever headers it
// sends, so a client cannot choose its rate-limit key or the address the audit
// log records. The first request from such a peer that carries forwarding
// headers the server ignores is logged with the peer's address in ip and the
// header names in headers, once per peer and for up to MaxLoggedIgnoredPeers
// peers per process, so an operator behind a proxy learns which address to
// trust. Other pods can send forwarding headers too, so a logged peer is not
// necessarily the proxy.
func ClientIPMiddleware(trustedProxyNets []*net.IPNet) func(http.Handler) http.Handler {
	ignored := &ignoredPeerLog{}
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			peer := remoteAddrIP(r)
			trust := judgePeer(peer, trustedProxyNets)

			ip := peer
			if trust == peerTrusted {
				ip = forwardedClientIP(r, peer, trustedProxyNets)
			} else if headers := ignoredForwardingHeaders(r, trust); len(headers) > 0 {
				ignored.warn(r, peer, headers)
			}

			ctx := appctx.WithClientIP(r.Context(), ip)
			ctx = context.WithValue(ctx, requestOriginCtxKey, resolveRequestOrigin(r, trust))
			next.ServeHTTP(w, r.WithContext(ctx))
		})
	}
}

// MaxLoggedIgnoredPeers is how many distinct peers ClientIPMiddleware names in
// its "Forwarding headers ignored" warning before it stops logging, so a
// server that clients reach directly cannot be made to log without bound.
const MaxLoggedIgnoredPeers = 16

// ignoredPeerLog remembers the peers ClientIPMiddleware has warned about.
type ignoredPeerLog struct {
	peers sync.Map // peer address -> struct{}
	count atomic.Int32
}

// warn logs the first ignored forwarding headers from peer.
func (l *ignoredPeerLog) warn(r *http.Request, peer string, headers []string) {
	if l.count.Load() >= MaxLoggedIgnoredPeers {
		return
	}
	if _, seen := l.peers.LoadOrStore(peer, struct{}{}); seen {
		return
	}
	if l.count.Add(1) > MaxLoggedIgnoredPeers {
		return
	}
	slog.WarnContext(r.Context(),
		"Forwarding headers ignored because the peer is not a trusted proxy; "+
			"behind a reverse proxy or an ingress controller, add its address or range to --trusted-proxies "+
			"(INVENTARIO_RUN_TRUSTED_PROXIES), or every client shares the proxy's rate limits",
		"ip", peer,
		"headers", strings.Join(headers, ","))
}

// clientIP returns the client address ClientIPMiddleware stored for r, or the
// TCP peer address when r did not pass through it. Both answers ignore proxy
// headers from a peer that is not a trusted proxy.
func clientIP(r *http.Request) string {
	if ip := appctx.ClientIPFromContext(r.Context()); ip != "" {
		return ip
	}
	return remoteAddrIP(r)
}

// ipv6RateLimitMask is the network an IPv6 client is counted under.
var ipv6RateLimitMask = net.CIDRMask(64, 128)

// rateLimitKey returns the key the per-address rate limits count the client ip
// under. An IPv4 client, an IPv4-mapped IPv6 one included, is counted by its
// address. An IPv6 client is counted by its /64 network, written as
// "2001:db8:1:2::/64": a subscriber usually holds a whole /64 and could
// otherwise take a fresh budget from every address in it. A value that is not
// an address is returned unchanged.
//
// Only the rate limits use this key. The audit log, the session list, the
// sign-in history and the ip on log lines keep the address clientIP returns.
func rateLimitKey(ip string) string {
	parsed := net.ParseIP(ip)
	if parsed == nil {
		return ip
	}
	if v4 := parsed.To4(); v4 != nil {
		return v4.String()
	}
	return (&net.IPNet{IP: parsed.Mask(ipv6RateLimitMask), Mask: ipv6RateLimitMask}).String()
}

// forwardedClientIP returns the client a trusted peer names, following the
// rules documented on ClientIPMiddleware.
func forwardedClientIP(r *http.Request, peer string, trustedProxyNets []*net.IPNet) string {
	// Values, not Get: a proxy may add its own X-Forwarded-For line instead of
	// extending the one it received, and the first line is the client's.
	hops := strings.Split(strings.Join(r.Header.Values("X-Forwarded-For"), ","), ",")
	for _, hop := range slices.Backward(hops) {
		hop = strings.TrimSpace(hop)
		if hop == "" {
			continue
		}
		ip := parseForwardedIP(hop)
		if ip == nil {
			return peer
		}
		if !ipInNets(ip, trustedProxyNets) {
			return ip.String()
		}
	}

	if ip := parseForwardedIP(strings.TrimSpace(r.Header.Get("X-Real-IP"))); ip != nil {
		return ip.String()
	}

	return peer
}

// requestOriginCtxKey carries the requestOrigin ClientIPMiddleware resolved.
const requestOriginCtxKey ctxValueKey = "requestOrigin"

// requestOrigin is how the client reached the server.
type requestOrigin struct {
	// secure reports that the client's connection is HTTPS. It decides the
	// Secure flag on cookies and the HSTS header.
	secure bool
	// scheme is "https" or "http", for links back to the server.
	scheme string
	// host is the host the client asked for, for links back to the server.
	host string
}

// connectionOrigin is what the connection itself says, with every forwarding
// header ignored.
func connectionOrigin(r *http.Request) requestOrigin {
	if r.TLS != nil {
		return requestOrigin{secure: true, scheme: "https", host: r.Host}
	}
	return requestOrigin{scheme: "http", host: r.Host}
}

// peerTrust is ClientIPMiddleware's one decision about the TCP peer, which
// every forwarding header is read against.
type peerTrust int

const (
	// peerUntrusted: the peer is not in the trusted proxy list.
	peerUntrusted peerTrust = iota
	// peerNoList: the trusted proxy list is empty, so no peer is trusted,
	// but X-Forwarded-Proto: https still counts (see ClientIPMiddleware).
	peerNoList
	// peerTrusted: the peer is in the trusted proxy list.
	peerTrusted
)

// judgePeer decides whether peer is a trusted proxy.
func judgePeer(peer string, trustedProxyNets []*net.IPNet) peerTrust {
	switch {
	case len(trustedProxyNets) == 0:
		return peerNoList
	case isTrustedProxyIP(peer, trustedProxyNets):
		return peerTrusted
	default:
		return peerUntrusted
	}
}

// honorsProto reports whether X-Forwarded-Proto proto, as forwardedProto
// returns it, is acted on for a peer judged trust.
func honorsProto(trust peerTrust, proto string) bool {
	switch trust {
	case peerTrusted:
		return proto != ""
	case peerNoList:
		return proto == "https"
	default:
		return false
	}
}

// resolveRequestOrigin implements the scheme and host rules documented on
// ClientIPMiddleware.
func resolveRequestOrigin(r *http.Request, trust peerTrust) requestOrigin {
	origin := connectionOrigin(r)
	if proto := forwardedProto(r); honorsProto(trust, proto) {
		origin.scheme = proto
		// A TLS connection stays secure even when a trusted proxy reports that
		// the client used plain HTTP; only the links follow the proxy.
		origin.secure = origin.secure || proto == "https"
	}
	if trust == peerTrusted {
		if host := forwardedHost(r); host != "" {
			origin.host = host
		}
	}
	return origin
}

// forwardedProto returns the first X-Forwarded-Proto entry, lowercased, when
// it is "http" or "https", and "" otherwise. A proxy chain lists the scheme the
// client used first.
func forwardedProto(r *http.Request) string {
	proto, _, _ := strings.Cut(r.Header.Get("X-Forwarded-Proto"), ",")
	proto = strings.ToLower(strings.TrimSpace(proto))
	if proto == "http" || proto == "https" {
		return proto
	}
	return ""
}

// forwardedHost returns the first X-Forwarded-Host entry, or "".
//
// forwardedProto and forwardedHost take the first comma entry of the first
// header line, while X-Forwarded-For is walked from the right. Behind a
// trusted proxy that appends to these headers instead of overwriting them,
// the client chooses the value. That is harmless only while requestHost's one
// consumer is the invite link fallback, which reaches nothing but the stub
// email provider (see buildInviteURL). A new consumer that sends delivered
// email or builds an absolute URL must take its base from
// services.TenantLinks instead: --public-url, the tenant's stored domain, or
// its slug host under --tenant-base-domain.
func forwardedHost(r *http.Request) string {
	host, _, _ := strings.Cut(r.Header.Get("X-Forwarded-Host"), ",")
	return strings.TrimSpace(host)
}

// ignoredForwardingHeaders names the forwarding headers that a peer judged
// trust sent and ClientIPMiddleware does not act on.
func ignoredForwardingHeaders(r *http.Request, trust peerTrust) []string {
	if trust == peerTrusted {
		return nil
	}
	var names []string
	for _, name := range []string{"X-Forwarded-For", "X-Real-IP", "X-Forwarded-Host"} {
		if r.Header.Get(name) != "" {
			names = append(names, name)
		}
	}
	if r.Header.Get("X-Forwarded-Proto") != "" && !honorsProto(trust, forwardedProto(r)) {
		names = append(names, "X-Forwarded-Proto")
	}
	return names
}

// originOf returns the requestOrigin ClientIPMiddleware stored for r, or what
// the connection says when r did not pass through it.
func originOf(r *http.Request) requestOrigin {
	if origin, ok := r.Context().Value(requestOriginCtxKey).(requestOrigin); ok {
		return origin
	}
	return connectionOrigin(r)
}

// requestIsTLS reports whether the client reached the server over HTTPS,
// directly or through a proxy that terminated TLS, as ClientIPMiddleware
// resolved it. It decides the Secure flag on cookies and the HSTS header.
func requestIsTLS(r *http.Request) bool {
	return originOf(r).secure
}

// requestScheme reports the scheme the client used, "https" or "http", as
// ClientIPMiddleware resolved it, for links back to the server.
func requestScheme(r *http.Request) string {
	return originOf(r).scheme
}

// requestHost reports the host the client asked for, as ClientIPMiddleware
// resolved it. The client can choose it: r.Host when it connects directly, and
// the first X-Forwarded-Host entry behind a trusted proxy that appends (see
// forwardedHost). Its one consumer is the stub-only invite link fallback; a
// consumer that sends delivered email or builds an absolute URL must use
// --public-url instead.
func requestHost(r *http.Request) string {
	return originOf(r).host
}

// parseForwardedIP reads one forwarding-header entry: a bare address, or an
// address with a port ("203.0.113.7:4711", "[2001:db8::7]:443"), which some
// proxies write.
func parseForwardedIP(value string) net.IP {
	if value == "" {
		return nil
	}
	if ip := net.ParseIP(value); ip != nil {
		return ip
	}
	host, _, err := net.SplitHostPort(value)
	if err != nil {
		return nil
	}
	return net.ParseIP(host)
}

func isTrustedProxyIP(ipStr string, trustedProxyNets []*net.IPNet) bool {
	if len(trustedProxyNets) == 0 {
		return false
	}
	ip := net.ParseIP(strings.TrimSpace(ipStr))
	if ip == nil {
		return false
	}
	return ipInNets(ip, trustedProxyNets)
}

func ipInNets(ip net.IP, nets []*net.IPNet) bool {
	for _, ipNet := range nets {
		if ipNet != nil && ipNet.Contains(ip) {
			return true
		}
	}
	return false
}

// remoteAddrIP extracts the host from r.RemoteAddr, the TCP peer, ignoring
// all proxy headers.
func remoteAddrIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err == nil {
		return host
	}
	return r.RemoteAddr
}
