package apiserver

import (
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

// ClientIPMiddleware resolves the address of the client a request comes from
// and stores it in the request context (appctx.WithClientIP). Every per-address
// rate limit reads it from there, and so do the limiters' log lines, the audit
// log and the IP recorded for sessions and sign-ins, so they all name the same
// client. It belongs at the root of the router, ahead of everything that reads
// the address.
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
// A peer outside trustedProxyNets keeps its own address whatever headers it
// sends, so a client cannot choose its rate-limit key or the address the audit
// log records. The first request from such a peer that carries forwarding
// headers is logged with the peer's address in ip, once per peer and for up to
// MaxLoggedIgnoredPeers peers per process, so an operator behind a proxy
// learns which address to trust. Other pods can send forwarding headers too,
// so a logged peer is not necessarily the proxy.
func ClientIPMiddleware(trustedProxyNets []*net.IPNet) func(http.Handler) http.Handler {
	ignored := &ignoredPeerLog{}
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			ip, headersIgnored := resolveClientIP(r, trustedProxyNets)
			if headersIgnored {
				ignored.warn(r, ip)
			}
			next.ServeHTTP(w, r.WithContext(appctx.WithClientIP(r.Context(), ip)))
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
func (l *ignoredPeerLog) warn(r *http.Request, peer string) {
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
		"ip", peer)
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

// resolveClientIP implements the rules documented on ClientIPMiddleware. The
// second result reports that the peer is not trusted and sent forwarding
// headers anyway, which were ignored.
func resolveClientIP(r *http.Request, trustedProxyNets []*net.IPNet) (string, bool) {
	peer := remoteAddrIP(r)
	if !isTrustedProxyIP(peer, trustedProxyNets) {
		ignored := r.Header.Get("X-Forwarded-For") != "" || r.Header.Get("X-Real-IP") != ""
		return peer, ignored
	}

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
			return peer, false
		}
		if !ipInNets(ip, trustedProxyNets) {
			return ip.String(), false
		}
	}

	if ip := parseForwardedIP(strings.TrimSpace(r.Header.Get("X-Real-IP"))); ip != nil {
		return ip.String(), false
	}

	return peer, false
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
