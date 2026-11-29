package apiserver_test

import (
	"context"
	"maps"
	"net"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

const (
	trustedProxyPeer = "10.0.0.2:41000"
	clientA          = "203.0.113.10"
	clientB          = "203.0.113.20"
)

func trustedProxyNets() []*net.IPNet {
	return must.Must(apiserver.ParseTrustedProxyCIDRs("10.0.0.0/8, fd00::/8"))
}

func TestClientIPMiddleware(t *testing.T) {
	tests := []struct {
		name       string
		trusted    []*net.IPNet
		remoteAddr string
		header     http.Header
		want       string
	}{
		{
			name:       "no trusted proxies: a forged X-Forwarded-For is ignored",
			remoteAddr: "198.51.100.9:1234",
			header:     http.Header{"X-Forwarded-For": {clientA}},
			want:       "198.51.100.9",
		},
		{
			name:       "untrusted peer: forged X-Forwarded-For and X-Real-IP are ignored",
			trusted:    trustedProxyNets(),
			remoteAddr: "198.51.100.9:1234",
			header:     http.Header{"X-Forwarded-For": {clientA}, "X-Real-Ip": {clientB}},
			want:       "198.51.100.9",
		},
		{
			name:       "trusted proxy: the client it forwards",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{"X-Forwarded-For": {clientA}},
			want:       clientA,
		},
		{
			name:       "trusted proxy: an entry the client wrote left of the proxy's is ignored",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{"X-Forwarded-For": {"198.51.100.66, " + clientA}},
			want:       clientA,
		},
		{
			name:       "multi-hop: trusted inner proxies are skipped",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{"X-Forwarded-For": {clientA + ", 10.1.2.3, 10.4.5.6"}},
			want:       clientA,
		},
		{
			name:       "multi-hop: the walk stops at the first hop that is not a trusted proxy",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{"X-Forwarded-For": {clientA + ", 198.51.100.7, 10.1.2.3"}},
			want:       "198.51.100.7",
		},
		{
			name:       "separate X-Forwarded-For lines are read as one list",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{"X-Forwarded-For": {"198.51.100.66", clientA}},
			want:       clientA,
		},
		{
			name:       "an entry with a port",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{"X-Forwarded-For": {clientA + ":4711"}},
			want:       clientA,
		},
		{
			name:       "an entry that is not an address ends the walk at the peer",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{"X-Forwarded-For": {"198.51.100.66, unknown"}},
			want:       "10.0.0.2",
		},
		{
			name:       "every hop a trusted proxy: X-Real-IP",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{"X-Forwarded-For": {"10.9.9.9"}, "X-Real-Ip": {clientB}},
			want:       clientB,
		},
		{
			name:       "every hop a trusted proxy and no X-Real-IP: the peer",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{"X-Forwarded-For": {"10.9.9.9"}},
			want:       "10.0.0.2",
		},
		{
			name:       "trusted proxy that sets only X-Real-IP",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{"X-Real-Ip": {clientB}},
			want:       clientB,
		},
		{
			name:       "trusted proxy without forwarding headers: the peer",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{},
			want:       "10.0.0.2",
		},
		{
			name:       "IPv6: the client a trusted IPv6 proxy forwards",
			trusted:    trustedProxyNets(),
			remoteAddr: "[fd00::2]:443",
			header:     http.Header{"X-Forwarded-For": {"2001:db8::10"}},
			want:       "2001:db8::10",
		},
		{
			name:       "IPv6: a forged header from an untrusted IPv6 peer is ignored",
			trusted:    trustedProxyNets(),
			remoteAddr: "[2001:db8::66]:443",
			header:     http.Header{"X-Forwarded-For": {"2001:db8::10"}},
			want:       "2001:db8::66",
		},
		{
			name:       "IPv6: trusted IPv6 inner proxies are skipped",
			trusted:    trustedProxyNets(),
			remoteAddr: "[fd00::2]:443",
			header:     http.Header{"X-Forwarded-For": {"2001:db8::10, fd00::7"}},
			want:       "2001:db8::10",
		},
		{
			name:       "IPv6: a bracketed entry with a port",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{"X-Forwarded-For": {"[2001:db8::10]:443"}},
			want:       "2001:db8::10",
		},
		{
			name:       "IPv6: the canonical form is returned",
			trusted:    trustedProxyNets(),
			remoteAddr: trustedProxyPeer,
			header:     http.Header{"X-Forwarded-For": {"2001:DB8:0:0::10"}},
			want:       "2001:db8::10",
		},
		{
			name:       "IPv6: an IPv4-mapped peer matches an IPv4 range",
			trusted:    trustedProxyNets(),
			remoteAddr: "[::ffff:10.0.0.2]:41000",
			header:     http.Header{"X-Forwarded-For": {clientA}},
			want:       clientA,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			var got string
			handler := apiserver.ClientIPMiddleware(tt.trusted)(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) {
				got = appctx.ClientIPFromContext(r.Context())
			}))

			req := httptest.NewRequest(http.MethodGet, "/api/v1/currencies", nil)
			req.RemoteAddr = tt.remoteAddr
			req.Header = tt.header
			handler.ServeHTTP(httptest.NewRecorder(), req)

			c.Assert(got, qt.Equals, tt.want)
		})
	}
}

func TestTrustsEveryPeer(t *testing.T) {
	tests := []struct {
		name string
		list string
		want bool
	}{
		{name: "empty list", list: "", want: false},
		{name: "pod CIDR", list: "10.42.0.0/16", want: false},
		{name: "private ranges and a ULA", list: "10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, fc00::/7", want: false},
		{name: "every IPv4 address", list: "10.42.0.0/16, 0.0.0.0/0", want: true},
		{name: "every IPv6 address", list: "::/0", want: true},
		{name: "every IPv4 address, IPv4-mapped", list: "::ffff:0:0/96", want: true},
		{name: "half of IPv4, IPv4-mapped", list: "::ffff:0:0/97", want: false},
		{name: "an IPv4-mapped /24", list: "::ffff:10.0.0.0/120", want: false},
		{name: "a single address", list: "10.0.0.2", want: false},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			nets, err := apiserver.ParseTrustedProxyCIDRs(tt.list)
			c.Assert(err, qt.IsNil)
			c.Assert(apiserver.TrustsEveryPeer(nets), qt.Equals, tt.want)
		})
	}
}

func TestClientIPMiddleware_LogsEachIgnoredPeerOnce(t *testing.T) {
	c := qt.New(t)
	logs := captureLogs(c)
	handler := apiserver.ClientIPMiddleware(trustedProxyNets())(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {}))
	send := func(remoteAddr string) {
		req := httptest.NewRequest(http.MethodGet, "/", nil)
		req.RemoteAddr = remoteAddr
		req.Header.Set("X-Forwarded-For", clientA)
		handler.ServeHTTP(httptest.NewRecorder(), req)
	}

	send("192.0.2.7:4711")
	send("192.0.2.7:4712")
	send("192.0.2.8:4711")
	send(trustedProxyPeer)

	records := logs.records(c, ignoredHeadersMsg)
	c.Assert(records, qt.HasLen, 2)
	c.Assert(records[0]["ip"], qt.Equals, "192.0.2.7")
	c.Assert(records[1]["ip"], qt.Equals, "192.0.2.8")
}

func TestClientIPMiddleware_StopsLoggingIgnoredPeersAtTheCap(t *testing.T) {
	c := qt.New(t)
	logs := captureLogs(c)
	handler := apiserver.ClientIPMiddleware(trustedProxyNets())(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {}))
	for i := range apiserver.MaxLoggedIgnoredPeers + 3 {
		req := httptest.NewRequest(http.MethodGet, "/", nil)
		req.RemoteAddr = "192.0.2." + strconv.Itoa(i+1) + ":4711"
		req.Header.Set("X-Real-IP", clientA)
		handler.ServeHTTP(httptest.NewRecorder(), req)
	}

	c.Assert(logs.records(c, ignoredHeadersMsg), qt.HasLen, apiserver.MaxLoggedIgnoredPeers)
}

// TestClientIPMiddleware_LogsIgnoredSchemeAndHostHeaders checks that the
// warning also names a peer whose X-Forwarded-Proto or X-Forwarded-Host the
// server ignores, and lists the ignored headers.
func TestClientIPMiddleware_LogsIgnoredSchemeAndHostHeaders(t *testing.T) {
	const ignoringPeer = "192.0.2.7:4711"
	tests := []struct {
		name    string
		trusted []*net.IPNet
		peer    string
		header  http.Header
		want    []any
	}{
		{
			name:    "untrusted peer: X-Forwarded-Proto",
			trusted: trustedProxyNets(),
			peer:    ignoringPeer,
			header:  http.Header{"X-Forwarded-Proto": {"https"}},
			want:    []any{"X-Forwarded-Proto"},
		},
		{
			name:    "untrusted peer: X-Forwarded-Host",
			trusted: trustedProxyNets(),
			peer:    ignoringPeer,
			header:  http.Header{"X-Forwarded-Host": {"inventory.example.org"}},
			want:    []any{"X-Forwarded-Host"},
		},
		{
			name:    "untrusted peer: every forwarding header",
			trusted: trustedProxyNets(),
			peer:    ignoringPeer,
			header: http.Header{
				"X-Forwarded-For":   {clientA},
				"X-Real-Ip":         {clientB},
				"X-Forwarded-Host":  {"inventory.example.org"},
				"X-Forwarded-Proto": {"https"},
			},
			want: []any{"X-Forwarded-For,X-Real-IP,X-Forwarded-Host,X-Forwarded-Proto"},
		},
		{
			name:   "no trusted list: X-Forwarded-Proto: https counts and is not logged",
			peer:   ignoringPeer,
			header: http.Header{"X-Forwarded-Proto": {"https"}},
			want:   nil,
		},
		{
			name:   "no trusted list: X-Forwarded-Proto: http is ignored",
			peer:   ignoringPeer,
			header: http.Header{"X-Forwarded-Proto": {"http"}},
			want:   []any{"X-Forwarded-Proto"},
		},
		{
			name:    "trusted proxy: nothing is ignored",
			trusted: trustedProxyNets(),
			peer:    trustedProxyPeer,
			header:  http.Header{"X-Forwarded-Proto": {"https"}, "X-Forwarded-Host": {"inventory.example.org"}},
			want:    nil,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			logs := captureLogs(c)
			handler := apiserver.ClientIPMiddleware(tt.trusted)(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {}))

			req := httptest.NewRequest(http.MethodGet, "/", nil)
			req.RemoteAddr = tt.peer
			req.Header = tt.header
			handler.ServeHTTP(httptest.NewRecorder(), req)

			var got []any
			for _, record := range logs.records(c, ignoredHeadersMsg) {
				got = append(got, record["headers"])
			}
			c.Assert(got, qt.DeepEquals, tt.want)
		})
	}
}

const ignoredHeadersMsg = "Forwarding headers ignored because the peer is not a trusted proxy; " +
	"behind a reverse proxy or an ingress controller, add its address or range to --trusted-proxies " +
	"(INVENTARIO_RUN_TRUSTED_PROXIES), or every client shares the proxy's rate limits"

// perAddressLimiters lists every middleware that keys a rate limit on the
// client address, each with a fresh limiter and the budget it starts from.
func perAddressLimiters(t *testing.T) []struct {
	name       string
	middleware func(http.Handler) http.Handler
	limit      int
} {
	t.Helper()
	global := services.NewInMemoryGlobalRateLimiter(10, time.Hour)
	t.Cleanup(global.Stop)
	return []struct {
		name       string
		middleware func(http.Handler) http.Handler
		limit      int
	}{
		{name: "login", middleware: apiserver.AuthLoginRateLimitMiddleware(services.NewInMemoryAuthRateLimiter()), limit: 5},
		{name: "refresh", middleware: apiserver.AuthRefreshRateLimitMiddleware(services.NewInMemoryAuthRateLimiter()), limit: 60},
		{name: "registration", middleware: apiserver.RegistrationRateLimitMiddleware(services.NewInMemoryAuthRateLimiter()), limit: 3},
		{name: "public scan", middleware: apiserver.PublicScanRateLimitMiddleware(services.NewInMemoryAuthRateLimiter()), limit: 3},
		{name: "global", middleware: apiserver.GlobalRateLimitMiddleware(global), limit: 10},
	}
}

// remainingAfter sends one request from peer, with X-Forwarded-For set to xff
// when it is not empty, and returns the X-RateLimit-Remaining it answers.
func remainingAfter(handler http.Handler, peer, xff string) string {
	req := httptest.NewRequest(http.MethodPost, "/", strings.NewReader("{}"))
	req.RemoteAddr = peer
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Forwarded-For", xff)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	return rec.Header().Get("X-RateLimit-Remaining")
}

func TestPerAddressRateLimiters_ClientsBehindTrustedProxyGetSeparateBudgets(t *testing.T) {
	for _, tt := range perAddressLimiters(t) {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			handler := apiserver.ClientIPMiddleware(trustedProxyNets())(tt.middleware(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
				w.WriteHeader(http.StatusOK)
			})))

			c.Assert(remainingAfter(handler, trustedProxyPeer, clientA), qt.Equals, strconv.Itoa(tt.limit-1))
			c.Assert(remainingAfter(handler, trustedProxyPeer, clientA), qt.Equals, strconv.Itoa(tt.limit-2))
			// Same proxy, another client: a budget of its own.
			c.Assert(remainingAfter(handler, trustedProxyPeer, clientB), qt.Equals, strconv.Itoa(tt.limit-1))
		})
	}
}

func TestPerAddressRateLimiters_ForgedHeaderFromUntrustedPeerDoesNotMoveBucket(t *testing.T) {
	for _, tt := range perAddressLimiters(t) {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			handler := apiserver.ClientIPMiddleware(trustedProxyNets())(tt.middleware(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
				w.WriteHeader(http.StatusOK)
			})))

			const untrustedPeer = "198.51.100.9:1234"
			c.Assert(remainingAfter(handler, untrustedPeer, clientA), qt.Equals, strconv.Itoa(tt.limit-1))
			// A new forged address each time still draws on the peer's budget.
			c.Assert(remainingAfter(handler, untrustedPeer, clientB), qt.Equals, strconv.Itoa(tt.limit-2))
			c.Assert(remainingAfter(handler, untrustedPeer, ""), qt.Equals, strconv.Itoa(tt.limit-3))
		})
	}
}

// TestPerAddressRateLimiters_CountIPv6ByTheSlash64 checks the rate-limit key:
// an IPv6 client is counted by its /64, an IPv4 client by its address, and an
// IPv4-mapped IPv6 address as the IPv4 address it carries.
func TestPerAddressRateLimiters_CountIPv6ByTheSlash64(t *testing.T) {
	type request struct{ peer, xff string }
	tests := []struct {
		name          string
		first, second request
		// spent is how many requests the second one's budget has counted
		// after it: 2 when it shares the first one's budget, 1 when not.
		spent int
	}{
		{
			name:   "two IPv6 addresses in one /64 share a budget",
			first:  request{peer: "[2001:db8:1:2::10]:4711"},
			second: request{peer: "[2001:db8:1:2:aaaa:bbbb:cccc:dddd]:4711"},
			spent:  2,
		},
		{
			name:   "two IPv6 clients a trusted proxy names in one /64 share a budget",
			first:  request{peer: trustedProxyPeer, xff: "2001:db8:1:2::10"},
			second: request{peer: trustedProxyPeer, xff: "2001:db8:1:2::11"},
			spent:  2,
		},
		{
			name:   "two /64s do not share a budget",
			first:  request{peer: "[2001:db8:1:2::10]:4711"},
			second: request{peer: "[2001:db8:1:3::10]:4711"},
			spent:  1,
		},
		{
			name:   "two IPv4 addresses do not share a budget",
			first:  request{peer: "203.0.113.10:4711"},
			second: request{peer: "203.0.113.11:4711"},
			spent:  1,
		},
		{
			name:   "an IPv4-mapped address shares the budget of its IPv4 address",
			first:  request{peer: "203.0.113.10:4711"},
			second: request{peer: "[::ffff:203.0.113.10]:4711"},
			spent:  2,
		},
		{
			name:   "two IPv4-mapped addresses do not share a budget",
			first:  request{peer: "[::ffff:203.0.113.10]:4711"},
			second: request{peer: "[::ffff:203.0.113.11]:4711"},
			spent:  1,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			for _, limiter := range perAddressLimiters(t) {
				t.Run(limiter.name, func(t *testing.T) {
					c := qt.New(t)

					handler := apiserver.ClientIPMiddleware(trustedProxyNets())(limiter.middleware(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
						w.WriteHeader(http.StatusOK)
					})))

					c.Assert(remainingAfter(handler, tt.first.peer, tt.first.xff), qt.Equals, strconv.Itoa(limiter.limit-1))
					c.Assert(remainingAfter(handler, tt.second.peer, tt.second.xff), qt.Equals, strconv.Itoa(limiter.limit-tt.spent))
				})
			}
		})
	}
}

// perAddressRoute is a route with a per-address rate limit.
type perAddressRoute struct {
	name   string
	method string
	path   string
	header http.Header
}

// perAddressRoutes lists every route with a per-address rate limit.
func perAddressRoutes() []perAddressRoute {
	return []perAddressRoute{
		{name: "login", method: http.MethodPost, path: "/api/v1/auth/login"},
		{name: "login MFA step", method: http.MethodPost, path: "/api/v1/auth/login/mfa"},
		{name: "refresh", method: http.MethodPost, path: "/api/v1/auth/refresh"},
		{name: "magic-link request", method: http.MethodPost, path: "/api/v1/auth/magic-link/request"},
		{name: "magic-link verify", method: http.MethodPost, path: "/api/v1/auth/magic-link/verify"},
		{name: "back-office login", method: http.MethodPost, path: "/api/v1/backoffice/auth/login"},
		{name: "back-office login MFA step", method: http.MethodPost, path: "/api/v1/backoffice/auth/login/mfa"},
		{name: "registration", method: http.MethodPost, path: "/api/v1/register"},
		{name: "resend verification", method: http.MethodPost, path: "/api/v1/resend-verification"},
		{name: "global limit on public reads", method: http.MethodGet, path: "/api/v1/currencies"},
		{
			name:   "API token address limit",
			method: http.MethodGet,
			path:   "/api/v1/groups",
			header: http.Header{"Authorization": {"Bearer " + models.APITokenPrefix + "not-a-real-token"}},
		},
	}
}

// rateLimitedRouteSender builds the full router with fresh rate limiters and
// returns a function that sends one request to route through a trusted proxy,
// on behalf of client, and returns the X-RateLimit-Remaining it answers.
func rateLimitedRouteSender(t *testing.T, route perAddressRoute) func(client string) string {
	t.Helper()
	params, _, _ := newParamsAreaRegistryOnly()
	params.TrustedProxyNets = trustedProxyNets()
	params.AuthRateLimiter = services.NewInMemoryAuthRateLimiter()
	global := services.NewInMemoryGlobalRateLimiter(100, time.Hour)
	t.Cleanup(global.Stop)
	params.GlobalRateLimiter = global
	handler := apiserver.APIServer(params, &mockRestoreWorker{})

	return func(client string) string {
		req := httptest.NewRequest(route.method, route.path, strings.NewReader("{}"))
		req.RemoteAddr = trustedProxyPeer
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Forwarded-For", client)
		maps.Copy(req.Header, route.header)
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		return rec.Header().Get("X-RateLimit-Remaining")
	}
}

// TestAPIServer_PerAddressRateLimitsUseTrustedProxyClient checks the wiring:
// every route with a per-address limit, reached through the full router, keys
// it on the client a trusted proxy forwards, so two users behind one ingress
// do not share a budget.
func TestAPIServer_PerAddressRateLimitsUseTrustedProxyClient(t *testing.T) {
	for _, tt := range perAddressRoutes() {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			send := rateLimitedRouteSender(t, tt)

			firstA := send(clientA)
			c.Assert(firstA, qt.Not(qt.Equals), "")
			secondA := send(clientA)
			c.Assert(secondA, qt.Not(qt.Equals), firstA)
			c.Assert(send(clientB), qt.Equals, firstA)
		})
	}
}

// TestAPIServer_PerAddressRateLimitsCountIPv6ByTheSlash64 checks that every
// route with a per-address limit counts an IPv6 client by its /64, so a client
// that rotates addresses inside its /64 keeps drawing on one budget.
func TestAPIServer_PerAddressRateLimitsCountIPv6ByTheSlash64(t *testing.T) {
	for _, tt := range perAddressRoutes() {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			send := rateLimitedRouteSender(t, tt)

			first := send("2001:db8:1:2::10")
			c.Assert(first, qt.Not(qt.Equals), "")
			// Another address in the same /64: the same budget, one spent.
			sameNetwork := send("2001:db8:1:2:aaaa:bbbb:cccc:dddd")
			c.Assert(sameNetwork, qt.Not(qt.Equals), first)
			// Another /64: a budget of its own.
			c.Assert(send("2001:db8:1:3::10"), qt.Equals, first)
		})
	}
}

// TestAPIServer_AuditLogRecordsTrustedProxyClient checks that the audit row of
// a sign-in names the client the rate limit counted, not the proxy and not an
// address the client wrote into X-Forwarded-For itself. For an IPv6 client it
// is the full address, although the rate limit counts the /64.
func TestAPIServer_AuditLogRecordsTrustedProxyClient(t *testing.T) {
	tests := []struct {
		name   string
		client string
	}{
		{name: "IPv4 client", client: clientA},
		{name: "IPv6 client", client: "2001:db8:1:2::10"},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			params, _, _ := newParamsAreaRegistryOnly()
			params.TrustedProxyNets = trustedProxyNets()
			handler := apiserver.APIServer(params, &mockRestoreWorker{})

			req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/login",
				strings.NewReader(`{"email":"test@example.com","password":"wrong-password"}`))
			req.RemoteAddr = trustedProxyPeer
			req.Header.Set("Content-Type", "application/json")
			req.Header.Set("X-Forwarded-For", "198.51.100.66, "+tt.client)
			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, req)
			c.Assert(rec.Code, qt.Equals, http.StatusUnauthorized)

			entries := must.Must(params.FactorySet.AuditLogRegistry.ListByAction(context.Background(), "login"))
			c.Assert(entries, qt.HasLen, 1)
			c.Assert(entries[0].IPAddress, qt.Equals, tt.client)
		})
	}
}
