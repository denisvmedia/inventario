import { afterEach, beforeEach, describe, expect, it, vi, onTestFinished } from "vitest"
import { http, HttpError, __resetHttpForTests, withSignOut } from "@/lib/http"
import {
  clearAuth,
  getAccessToken,
  getCsrfToken,
  getImpersonationReturn,
  setAccessToken,
  setCsrfToken,
  setImpersonationReturn,
} from "@/lib/auth-storage"
import {
  clearBackofficeAuth,
  getBackofficeAccessToken,
  setBackofficeAccessToken,
  setBackofficeCsrfToken,
} from "@/features/backoffice/auth/storage"
import { __resetGroupContextForTests, setCurrentGroupSlug } from "@/lib/group-context"
import {
  __resetNavigationForTests,
  setHardRedirect,
  setNavigateToLogin,
  setNavigateToMaintenance,
} from "@/lib/navigation"
import { server } from "@/test/server"
import { http as msw, HttpResponse } from "msw"

// MSW node interceptors match against the absolute URL the browser would
// build from the relative path the wrapper produces — i.e. `${origin}/api/v1...`.
// jsdom defaults the origin to http://localhost:3000.
const api = (path: string) => `${window.location.origin}/api/v1${path}`

beforeEach(() => {
  // jsdom has no Web Locks; a test that stubbed one must not leak it into the
  // next, which asserts the fallback path.
  Reflect.deleteProperty(navigator as object, "locks")
  clearAuth()
  clearBackofficeAuth()
  __resetGroupContextForTests()
  __resetNavigationForTests()
  __resetHttpForTests()
})

afterEach(() => {
  vi.restoreAllMocks()
})

describe("group-scoped URL rewriting", () => {
  it.each([
    "/locations",
    "/locations/abc-123",
    "/areas",
    "/commodities",
    "/commodities/values",
    "/commodities/abc/files",
    "/files",
    "/files?category=images",
    "/exports",
    "/tags",
    "/upload-slots",
    "/uploads",
    "/settings",
    "/search",
  ])("rewrites %s when a group is active", async (path) => {
    setCurrentGroupSlug("household")
    let captured: string | null = null
    server.use(
      msw.get(/.*/, ({ request }) => {
        captured = new URL(request.url).pathname + new URL(request.url).search
        return HttpResponse.json({ ok: true })
      })
    )
    await http.get(path)
    expect(captured).not.toBeNull()
    expect(captured!.startsWith("/api/v1/g/household/")).toBe(true)
  })

  it("does NOT rewrite /auth/login even when a group is active", async () => {
    setCurrentGroupSlug("household")
    let captured: string | null = null
    server.use(
      msw.post(api("/auth/login"), ({ request }) => {
        captured = new URL(request.url).pathname
        return HttpResponse.json({ access_token: "t" })
      })
    )
    await http.post("/auth/login", { email: "x", password: "y" })
    expect(captured).toBe("/api/v1/auth/login")
  })

  it.each(["/auth/me", "/groups", "/profile", "/registration"])(
    "does not rewrite non-group path %s",
    async (path) => {
      setCurrentGroupSlug("household")
      let captured: string | null = null
      server.use(
        msw.get(/.*/, ({ request }) => {
          captured = new URL(request.url).pathname
          return HttpResponse.json({ ok: true })
        })
      )
      await http.get(path)
      expect(captured).toBe(`/api/v1${path}`)
    }
  )

  it("encodes the slug to keep reserved characters safe", async () => {
    setCurrentGroupSlug("a/b c")
    let captured: string | null = null
    server.use(
      msw.get(/.*/, ({ request }) => {
        captured = new URL(request.url).pathname
        return HttpResponse.json({ ok: true })
      })
    )
    await http.get("/files")
    expect(captured).toBe("/api/v1/g/a%2Fb%20c/files")
  })

  it("does not rewrite when no group is set, even for group-scoped prefixes", async () => {
    let captured: string | null = null
    server.use(
      msw.get(/.*/, ({ request }) => {
        captured = new URL(request.url).pathname
        return HttpResponse.json({ ok: true })
      })
    )
    await http.get("/commodities")
    expect(captured).toBe("/api/v1/commodities")
  })

  it("honors skipGroupRewrite", async () => {
    setCurrentGroupSlug("household")
    let captured: string | null = null
    server.use(
      msw.get(/.*/, ({ request }) => {
        captured = new URL(request.url).pathname
        return HttpResponse.json({ ok: true })
      })
    )
    await http.request("/commodities", { skipGroupRewrite: true })
    expect(captured).toBe("/api/v1/commodities")
  })

  it("URL slug wins over a stale slot when path is /g/:slug/*", async () => {
    // Models the URL-shape-reconciliation race: the slot still holds the
    // old slug from the previous mirror effect, but window.location has
    // already replaced to the corrected slug. The http client must read
    // the URL, not the stale slot — otherwise the request 404s against
    // the wrong group (see GroupContext.tsx URL-shape reconciliation).
    const original = window.location
    Object.defineProperty(window, "location", {
      configurable: true,
      writable: true,
      value: { ...original, pathname: "/g/right-slug/dashboard" },
    })
    try {
      setCurrentGroupSlug("stale-slug")
      let captured: string | null = null
      server.use(
        msw.get(/.*/, ({ request }) => {
          captured = new URL(request.url).pathname
          return HttpResponse.json({ ok: true })
        })
      )
      await http.get("/commodities")
      expect(captured).toBe("/api/v1/g/right-slug/commodities")
    } finally {
      Object.defineProperty(window, "location", {
        configurable: true,
        writable: true,
        value: original,
      })
    }
  })

  it("reads ?g=<slug> from window.location.search on path-clean routes (#1679)", async () => {
    // Models the /profile auto-fill flow: BrowserRouter's setSearchParams
    // calls history.replaceState which updates window.location.search
    // synchronously, but the GroupProvider's slug-mirror useEffect lands
    // one tick later. The first group-scoped fetch fired in the same
    // commit (e.g. useDashboardData's `enabled` flipping true once
    // currentGroup resolves) must rewrite from the URL — otherwise it
    // 404s against `/commodities` and the profile snapshot stays as "—"
    // forever (#1679).
    const original = window.location
    Object.defineProperty(window, "location", {
      configurable: true,
      writable: true,
      value: { ...original, pathname: "/profile", search: "?g=household" },
    })
    try {
      // Slot deliberately null — simulates the pre-effect state.
      let captured: string | null = null
      server.use(
        msw.get(/.*/, ({ request }) => {
          captured = new URL(request.url).pathname
          return HttpResponse.json({ ok: true })
        })
      )
      await http.get("/commodities")
      expect(captured).toBe("/api/v1/g/household/commodities")
    } finally {
      Object.defineProperty(window, "location", {
        configurable: true,
        writable: true,
        value: original,
      })
    }
  })

  it("path /g/:slug/* still wins over ?g=<other> when both are present", async () => {
    // Sanity check: if the URL carries BOTH a path slug and a query
    // slug (e.g. a malformed redirect or hand-typed URL), the path is
    // authoritative — same precedence as before #1679.
    const original = window.location
    Object.defineProperty(window, "location", {
      configurable: true,
      writable: true,
      value: { ...original, pathname: "/g/canonical/dashboard", search: "?g=stale" },
    })
    try {
      let captured: string | null = null
      server.use(
        msw.get(/.*/, ({ request }) => {
          captured = new URL(request.url).pathname
          return HttpResponse.json({ ok: true })
        })
      )
      await http.get("/commodities")
      expect(captured).toBe("/api/v1/g/canonical/commodities")
    } finally {
      Object.defineProperty(window, "location", {
        configurable: true,
        writable: true,
        value: original,
      })
    }
  })
})

describe("auth + CSRF headers", () => {
  it("sends Authorization bearer when token is present", async () => {
    setAccessToken("token-abc")
    let auth: string | null = null
    server.use(
      msw.get(api("/auth/me"), ({ request }) => {
        auth = request.headers.get("authorization")
        return HttpResponse.json({ id: 1 })
      })
    )
    await http.get("/auth/me")
    expect(auth).toBe("Bearer token-abc")
  })

  it("attaches X-CSRF-Token to mutating requests", async () => {
    setCsrfToken("csrf-abc")
    let csrf: string | null = null
    server.use(
      msw.post(api("/auth/login"), ({ request }) => {
        csrf = request.headers.get("x-csrf-token")
        return HttpResponse.json({ access_token: "t" })
      })
    )
    await http.post("/auth/login", { email: "x", password: "y" })
    expect(csrf).toBe("csrf-abc")
  })

  it("does not attach X-CSRF-Token to GET", async () => {
    setCsrfToken("csrf-abc")
    let csrf: string | null = null
    server.use(
      msw.get(api("/auth/me"), ({ request }) => {
        csrf = request.headers.get("x-csrf-token")
        return HttpResponse.json({ id: 1 })
      })
    )
    await http.get("/auth/me")
    expect(csrf).toBeNull()
  })

  it("picks up X-CSRF-Token from response headers and persists it", async () => {
    server.use(
      msw.get(api("/auth/me"), () =>
        HttpResponse.json({ id: 1 }, { headers: { "X-CSRF-Token": "rotated-csrf" } })
      )
    )
    await http.get("/auth/me")
    expect(getCsrfToken()).toBe("rotated-csrf")
  })

  it("sends X-Auth-Check: user-initiated when requested", async () => {
    let header: string | null = null
    server.use(
      msw.get(api("/auth/me"), ({ request }) => {
        header = request.headers.get("x-auth-check")
        return HttpResponse.json({ id: 1 })
      })
    )
    await http.get("/auth/me", { authCheck: "user-initiated" })
    expect(header).toBe("user-initiated")
  })
})

// #1968: the two impersonation self-service endpoints live under /admin/*
// (so isBackofficePath would route them to the back-office token), but inside
// an active impersonation session the live credential is the imp token parked
// in TENANT storage. The BE reports active=true / accepts `end` ONLY for that
// imp token — a back-office token is dispatched to the plain back-office
// branch (active=false) or rejected (401). The http client therefore flips
// these two paths to the tenant plane while a return slot is set.
describe("impersonation credential plane (#1968)", () => {
  it("GET /admin/impersonation/current uses the tenant imp token when a return slot is set", async () => {
    // Both planes hold a token — the imp token (tenant) is the live identity,
    // the operator's back-office token still sits in back-office storage.
    setAccessToken("imp-token")
    setBackofficeAccessToken("operator-token")
    setImpersonationReturn({ targetUserId: "t1" })
    let auth: string | null = null
    server.use(
      msw.get(api("/admin/impersonation/current"), ({ request }) => {
        auth = request.headers.get("authorization")
        return HttpResponse.json({ active: true })
      })
    )
    await http.get("/admin/impersonation/current")
    expect(auth).toBe("Bearer imp-token")
  })

  it("POST /admin/impersonation/end uses the tenant imp token + tenant CSRF when a return slot is set", async () => {
    setAccessToken("imp-token")
    setCsrfToken("tenant-csrf")
    setBackofficeAccessToken("operator-token")
    setBackofficeCsrfToken("operator-csrf")
    setImpersonationReturn({ targetUserId: "t1" })
    let auth: string | null = null
    let csrf: string | null = null
    server.use(
      msw.post(api("/admin/impersonation/end"), ({ request }) => {
        auth = request.headers.get("authorization")
        csrf = request.headers.get("x-csrf-token")
        return HttpResponse.json({ access_token: "back-to-operator" })
      })
    )
    await http.post("/admin/impersonation/end", undefined, { skipAuthRefresh: true })
    expect(auth).toBe("Bearer imp-token")
    expect(csrf).toBe("tenant-csrf")
  })

  it("GET /admin/impersonation/current uses the back-office token when NO return slot is set (operator browsing admin)", async () => {
    // No impersonation session — an operator probing from the admin shell.
    setBackofficeAccessToken("operator-token")
    let auth: string | null = null
    server.use(
      msw.get(api("/admin/impersonation/current"), ({ request }) => {
        auth = request.headers.get("authorization")
        return HttpResponse.json({ active: false })
      })
    )
    await http.get("/admin/impersonation/current")
    expect(auth).toBe("Bearer operator-token")
  })

  it("other /admin/* paths still use the back-office token even during an impersonation session", async () => {
    // The slot-based override is scoped to the two impersonation endpoints —
    // any other /admin/* request stays on the back-office plane.
    setAccessToken("imp-token")
    setBackofficeAccessToken("operator-token")
    setImpersonationReturn({ targetUserId: "t1" })
    let auth: string | null = null
    server.use(
      msw.get(api("/admin/tenants"), ({ request }) => {
        auth = request.headers.get("authorization")
        return HttpResponse.json({ data: [], meta: {} })
      })
    )
    await http.get("/admin/tenants")
    expect(auth).toBe("Bearer operator-token")
  })
})

describe("error handling", () => {
  it("throws HttpError with status and parsed JSON body on 4xx", async () => {
    server.use(
      msw.get(api("/auth/me"), () => HttpResponse.json({ error: "nope" }, { status: 403 }))
    )
    await expect(http.get("/auth/me")).rejects.toMatchObject({
      name: "HttpError",
      status: 403,
      data: { error: "nope" },
    })
  })

  it("throws HttpError on 5xx (no swallowing — see #1210)", async () => {
    server.use(msw.get(api("/groups"), () => HttpResponse.json({ error: "boom" }, { status: 503 })))
    await expect(http.get("/groups")).rejects.toBeInstanceOf(HttpError)
  })

  it("503 bounces through navigateToMaintenance with Retry-After + X-Maintenance-Status headers (#1542)", async () => {
    server.use(
      msw.get(api("/groups"), () =>
        HttpResponse.json(null, {
          status: 503,
          headers: {
            "Retry-After": "900",
            "X-Maintenance-Status": "api=degraded,database=maintenance,storage=operational",
          },
        })
      )
    )
    const navigate = vi.fn()
    setNavigateToMaintenance(navigate)
    await expect(http.get("/groups")).rejects.toBeInstanceOf(HttpError)
    expect(navigate).toHaveBeenCalledOnce()
    expect(navigate).toHaveBeenCalledWith({
      retryAfter: "900",
      componentStatus: "api=degraded,database=maintenance,storage=operational",
    })
  })

  it("503 carrying a typed JSON:API product error (#1720/#1835) does NOT bounce to /maintenance", async () => {
    // Some endpoints use 503 to surface a typed product-level error rather
    // than an infra outage — `commodity_scan.provider_disabled` is the
    // canonical one (#1720, AI vision provider off by config). The feature
    // handler maps the typed code to an inline banner, so the global
    // 503 → /maintenance bounce must skip it; otherwise the shell unmounts
    // before the banner ever paints.
    server.use(
      msw.get(api("/groups"), () =>
        HttpResponse.json(
          {
            errors: [
              {
                code: "commodity_scan.provider_disabled",
                status: "503",
                title: "provider disabled",
              },
            ],
          },
          { status: 503 }
        )
      )
    )
    const navigate = vi.fn()
    setNavigateToMaintenance(navigate)
    await expect(http.get("/groups")).rejects.toBeInstanceOf(HttpError)
    expect(navigate).not.toHaveBeenCalled()
  })

  it("503 with an UNTYPED errors[] code (no dot) still bounces — guards against widening", async () => {
    // The typed-error detection keys off `code` containing a dot
    // (`<feature>.<reason>`). A plain string code without a dot is the
    // legacy/untyped shape and SHOULD still trigger the maintenance bounce.
    server.use(
      msw.get(api("/groups"), () =>
        HttpResponse.json(
          { errors: [{ code: "service_unavailable", status: "503" }] },
          { status: 503 }
        )
      )
    )
    const navigate = vi.fn()
    setNavigateToMaintenance(navigate)
    await expect(http.get("/groups")).rejects.toBeInstanceOf(HttpError)
    expect(navigate).toHaveBeenCalledOnce()
  })

  it("503 does NOT re-bounce when the user is already on /maintenance (#1542 — avoids reload loop)", async () => {
    server.use(msw.get(api("/groups"), () => HttpResponse.json(null, { status: 503 })))
    const navigate = vi.fn()
    setNavigateToMaintenance(navigate)
    const originalLocation = window.location
    // jsdom's `location` is a getter — override just the pathname for the
    // duration of this test so the early-return in the http client fires.
    Object.defineProperty(window, "location", {
      configurable: true,
      value: { ...originalLocation, pathname: "/maintenance" },
    })
    try {
      await expect(http.get("/groups")).rejects.toBeInstanceOf(HttpError)
      expect(navigate).not.toHaveBeenCalled()
    } finally {
      Object.defineProperty(window, "location", {
        configurable: true,
        value: originalLocation,
      })
    }
  })

  it("forwards AbortSignal to fetch", async () => {
    server.use(
      msw.get(api("/groups"), async () => {
        await new Promise((r) => setTimeout(r, 100))
        return HttpResponse.json({ ok: true })
      })
    )
    const ctl = new AbortController()
    const promise = http.get("/groups", { signal: ctl.signal })
    ctl.abort()
    await expect(promise).rejects.toThrow()
  })
})

describe("401 flow", () => {
  it("on /auth/login: does NOT call refresh, does NOT navigate, surfaces 401", async () => {
    const refresh = vi.fn()
    const navigate = vi.fn()
    setNavigateToLogin(navigate)
    server.use(
      msw.post(api("/auth/login"), () =>
        HttpResponse.json({ error: "bad creds" }, { status: 401 })
      ),
      msw.post(api("/auth/refresh"), () => {
        refresh()
        return HttpResponse.json({ access_token: "t" })
      })
    )
    await expect(http.post("/auth/login", { email: "x", password: "y" })).rejects.toMatchObject({
      status: 401,
    })
    expect(refresh).not.toHaveBeenCalled()
    expect(navigate).not.toHaveBeenCalled()
  })

  it("on /auth/login/mfa: does NOT call refresh, surfaces the server's message", async () => {
    const refresh = vi.fn()
    const navigate = vi.fn()
    setNavigateToLogin(navigate)
    server.use(
      msw.post(api("/auth/login/mfa"), () =>
        HttpResponse.json({ error: "Invalid code" }, { status: 401 })
      ),
      msw.post(api("/auth/refresh"), () => {
        refresh()
        return HttpResponse.json({ access_token: "t" })
      })
    )
    // Step 1 issues no tokens, so there is no session to refresh — a 401
    // here is a wrong code and the body is what the prompt has to render.
    await expect(
      http.post("/auth/login/mfa", { mfa_token: "challenge", totp_code: "000000" })
    ).rejects.toMatchObject({ status: 401, data: { error: "Invalid code" } })
    expect(refresh).not.toHaveBeenCalled()
    expect(navigate).not.toHaveBeenCalled()
  })

  it("on a normal request: refreshes, retries, returns success", async () => {
    setAccessToken("expired")
    setCurrentGroupSlug("household")
    let attempt = 0
    server.use(
      msw.get(api("/g/household/commodities"), ({ request }) => {
        attempt++
        if (attempt === 1) {
          return HttpResponse.json({ error: "expired" }, { status: 401 })
        }
        return HttpResponse.json({ data: [], auth: request.headers.get("authorization") })
      }),
      msw.post(api("/auth/refresh"), () =>
        HttpResponse.json({ access_token: "fresh", csrf_token: "fresh-csrf" })
      )
    )
    const result = await http.get<{ data: unknown[]; auth: string }>("/commodities")
    expect(attempt).toBe(2)
    expect(getAccessToken()).toBe("fresh")
    expect(getCsrfToken()).toBe("fresh-csrf")
    expect(result.auth).toBe("Bearer fresh")
  })

  it("on refresh failure: clears auth and calls navigateToLogin", async () => {
    setAccessToken("expired")
    setCsrfToken("old-csrf")
    setCurrentGroupSlug("household")
    const navigate = vi.fn()
    setNavigateToLogin(navigate)
    server.use(
      msw.get(api("/g/household/commodities"), () =>
        HttpResponse.json({ error: "expired" }, { status: 401 })
      ),
      msw.post(api("/auth/refresh"), () =>
        HttpResponse.json({ error: "refresh-bad" }, { status: 401 })
      )
    )
    await expect(http.get("/commodities")).rejects.toBeInstanceOf(HttpError)
    expect(getAccessToken()).toBeNull()
    expect(getCsrfToken()).toBeNull()
    expect(navigate).toHaveBeenCalledOnce()
    expect(navigate.mock.calls[0][1]).toBe("session_expired")
  })

  it("backoffice 401 + no back-office session: does NOT navigate to /backoffice/login", async () => {
    // Regression: <ImpersonationProvider> in the tenant Shell probes
    // /admin/impersonation/current for every authenticated tenant user
    // (the banner consumer is on the tenant plane). After #1838 hardened
    // /admin/* on the back-office plane, the probe 401s for any user
    // without a back-office session. Before this guard, the http client
    // dutifully tried `/backoffice/auth/refresh` (404, no cookie), then
    // bounced the user to /backoffice/login on every tenant page render.
    // Verify the 401 surfaces to the caller's onError without any
    // navigation when there was no back-office session to "expire" in the
    // first place.
    setAccessToken("tenant-good")
    const navigate = vi.fn()
    setNavigateToLogin(navigate)
    server.use(
      msw.get(api("/admin/impersonation/current"), () =>
        HttpResponse.json({ error: "no operator session" }, { status: 401 })
      ),
      msw.post(api("/backoffice/auth/refresh"), () =>
        HttpResponse.json({ error: "no cookie" }, { status: 404 })
      )
    )
    await expect(http.get("/admin/impersonation/current")).rejects.toBeInstanceOf(HttpError)
    expect(navigate).not.toHaveBeenCalled()
    // Tenant session must survive — the back-office 401 is unrelated.
    expect(getAccessToken()).toBe("tenant-good")
  })

  it("backoffice 401 + had back-office session: DOES navigate to /backoffice/login", async () => {
    // Companion to the no-session case above: when a back-office operator
    // genuinely loses their session (refresh cookie expired or revoked),
    // the bounce to /backoffice/login is correct — there *was* something
    // to expire. Guard regressions where the guard becomes "never bounce."
    setBackofficeAccessToken("operator-stale")
    const navigate = vi.fn()
    setNavigateToLogin(navigate)
    server.use(
      msw.get(api("/admin/impersonation/current"), () =>
        HttpResponse.json({ error: "expired" }, { status: 401 })
      ),
      msw.post(api("/backoffice/auth/refresh"), () =>
        HttpResponse.json({ error: "refresh-bad" }, { status: 401 })
      )
    )
    await expect(http.get("/admin/impersonation/current")).rejects.toBeInstanceOf(HttpError)
    expect(getBackofficeAccessToken()).toBeNull()
    expect(navigate).toHaveBeenCalledOnce()
    expect(navigate.mock.calls[0][1]).toBe("session_expired")
    expect(navigate.mock.calls[0][2]).toBe("backoffice")
  })

  it("background /auth/me 401: does NOT clear auth or navigate", async () => {
    setAccessToken("possibly-still-good")
    const navigate = vi.fn()
    setNavigateToLogin(navigate)
    server.use(msw.get(api("/auth/me"), () => HttpResponse.json(null, { status: 401 })))
    await expect(http.get("/auth/me", { authCheck: "background" })).rejects.toMatchObject({
      status: 401,
    })
    expect(getAccessToken()).toBe("possibly-still-good")
    expect(navigate).not.toHaveBeenCalled()
  })

  it("single-flight refresh: concurrent 401s share one /auth/refresh call", async () => {
    setAccessToken("expired")
    setCurrentGroupSlug("household")
    let refreshCalls = 0
    let firstAttempts = 0
    let secondAttempts = 0
    server.use(
      msw.get(api("/g/household/commodities"), () => {
        firstAttempts++
        if (firstAttempts === 1) return HttpResponse.json(null, { status: 401 })
        return HttpResponse.json({ ok: "first" })
      }),
      msw.get(api("/g/household/locations"), () => {
        secondAttempts++
        if (secondAttempts === 1) return HttpResponse.json(null, { status: 401 })
        return HttpResponse.json({ ok: "second" })
      }),
      msw.post(api("/auth/refresh"), async () => {
        refreshCalls++
        await new Promise((r) => setTimeout(r, 20))
        return HttpResponse.json({ access_token: "fresh" })
      })
    )
    const [r1, r2] = await Promise.all([
      http.get<{ ok: string }>("/commodities"),
      http.get<{ ok: string }>("/locations"),
    ])
    expect(refreshCalls).toBe(1)
    expect(r1.ok).toBe("first")
    expect(r2.ok).toBe("second")
  })

  // #2166: tabs share one access token in localStorage, so on a simultaneous
  // expiry two of them present the same refresh cookie. The first rotates and
  // revokes that row; the second is then replaying a revoked row, which reuse
  // detection reads as theft and answers by revoking every session the user
  // has. Both tabs land on /login.
  //
  // The lock callback here stands in for having queued behind a peer that
  // rotated while we waited — the window the lock exists to close.
  it("adopts a peer tab's token rather than replaying the cookie it rotated", async () => {
    setAccessToken("shared-expiring-token")
    setCurrentGroupSlug("household")
    let refreshCalls = 0
    let attempts = 0
    server.use(
      msw.get(api("/g/household/locations"), () => {
        attempts++
        if (attempts === 1) return HttpResponse.json(null, { status: 401 })
        return HttpResponse.json({ ok: "adopted" })
      }),
      msw.post(api("/auth/refresh"), () => {
        refreshCalls++
        return HttpResponse.json({ access_token: "our-own-refresh" })
      })
    )
    withStubbedWebLocks(() => setAccessToken("peer-rotated-token"))

    const res = await http.get<{ ok: string }>("/locations")

    expect(res.ok).toBe("adopted")
    expect(refreshCalls).toBe(0)
    expect(getAccessToken()).toBe("peer-rotated-token")
  })

  // The same lock, with no peer having rotated: the token is unchanged, so the
  // tab does its own refresh exactly as before.
  it("refreshes normally when no peer rotated while it held the lock", async () => {
    setAccessToken("expired")
    setCurrentGroupSlug("household")
    let refreshCalls = 0
    let attempts = 0
    server.use(
      msw.get(api("/g/household/locations"), () => {
        attempts++
        if (attempts === 1) return HttpResponse.json(null, { status: 401 })
        return HttpResponse.json({ ok: "refreshed" })
      }),
      msw.post(api("/auth/refresh"), () => {
        refreshCalls++
        return HttpResponse.json({ access_token: "fresh" })
      })
    )
    withStubbedWebLocks(() => {})

    const res = await http.get<{ ok: string }>("/locations")

    expect(res.ok).toBe("refreshed")
    expect(refreshCalls).toBe(1)
    expect(getAccessToken()).toBe("fresh")
  })

  // Without Web Locks (a server reached over plain HTTP) two tabs can rotate
  // one cookie at once; the server refuses the later rotation while the
  // session lives on under the peer's token.
  it.each([
    ["before the refusal", 0],
    ["shortly after the refusal", 120],
  ])("takes a peer's token stored %s instead of signing out", async (_when, delayMs) => {
    setAccessToken("shared-expiring-token")
    setCurrentGroupSlug("household")
    const navigate = vi.fn()
    setNavigateToLogin(navigate)
    let refreshCalls = 0
    let attempts = 0
    server.use(
      msw.get(api("/g/household/locations"), () => {
        attempts++
        if (attempts === 1) return HttpResponse.json(null, { status: 401 })
        return HttpResponse.json({ ok: "peer" })
      }),
      msw.post(api("/auth/refresh"), () => {
        refreshCalls++
        if (delayMs === 0) setAccessToken("peer-rotated-token")
        else setTimeout(() => setAccessToken("peer-rotated-token"), delayMs)
        return HttpResponse.text("Refresh token expired or revoked", { status: 401 })
      })
    )

    const res = await http.get<{ ok: string }>("/locations")

    expect(res.ok).toBe("peer")
    expect(refreshCalls).toBe(1)
    expect(getAccessToken()).toBe("peer-rotated-token")
    expect(navigate).not.toHaveBeenCalled()
  })

  // CSRF tokens are per tab and come with a refresh, so a tab that takes a
  // peer's access token reads a current one before it retries a write.
  it.each([
    ["without Web Locks", false],
    ["after waiting for the lock", true],
  ])(
    "retries a write with a current CSRF token when it takes a peer's token %s",
    async (_w, locks) => {
      setAccessToken("shared-expiring-token")
      setCsrfToken("expired-csrf")
      setCurrentGroupSlug("household")
      const csrfSent: (string | null)[] = []
      server.use(
        msw.post(api("/g/household/locations"), ({ request }) => {
          csrfSent.push(request.headers.get("X-CSRF-Token"))
          if (csrfSent.length === 1) return HttpResponse.json(null, { status: 401 })
          return HttpResponse.json({ ok: true })
        }),
        msw.post(api("/auth/refresh"), () => {
          setAccessToken("peer-rotated-token")
          return HttpResponse.text("Refresh token expired or revoked", { status: 401 })
        }),
        msw.get(api("/auth/me"), ({ request }) =>
          request.headers.get("Authorization") === "Bearer peer-rotated-token"
            ? HttpResponse.json({}, { headers: { "X-CSRF-Token": "current-csrf" } })
            : HttpResponse.json(null, { status: 401 })
        )
      )
      if (locks) withStubbedWebLocks(() => setAccessToken("peer-rotated-token"))

      await http.post("/locations", { name: "Garage" })

      expect(csrfSent).toEqual(["expired-csrf", "current-csrf"])
    }
  )

  it("retries with the CSRF token it has when /auth/me does not answer in time", async () => {
    const realTimeout = AbortSignal.timeout.bind(AbortSignal)
    const timeout = vi.spyOn(AbortSignal, "timeout").mockImplementation(() => realTimeout(20))
    onTestFinished(() => timeout.mockRestore())
    setAccessToken("shared-expiring-token")
    setCsrfToken("own-csrf")
    setCurrentGroupSlug("household")
    const csrfSent: (string | null)[] = []
    server.use(
      msw.post(api("/g/household/locations"), ({ request }) => {
        csrfSent.push(request.headers.get("X-CSRF-Token"))
        if (csrfSent.length === 1) return HttpResponse.json(null, { status: 401 })
        return HttpResponse.json({ ok: true })
      }),
      msw.get(api("/auth/me"), () => new Promise<never>(() => {}))
    )
    withStubbedWebLocks(() => setAccessToken("peer-rotated-token"))

    await http.post("/locations", { name: "Garage" })

    expect(csrfSent).toEqual(["own-csrf", "own-csrf"])
    expect(timeout).toHaveBeenCalledOnce()
  })

  it("keeps the CSRF token of a user who signs in while /auth/me is read", async () => {
    const tokenFor = (userId: string) => `h.${btoa(JSON.stringify({ user_id: userId }))}.${userId}`
    setAccessToken(tokenFor("u1"))
    setCsrfToken("u1-csrf")
    setCurrentGroupSlug("household")
    server.use(
      msw.get(api("/g/household/locations"), () => HttpResponse.json(null, { status: 401 })),
      msw.get(api("/auth/me"), () => {
        setAccessToken(tokenFor("u2"))
        setCsrfToken("u2-csrf")
        return HttpResponse.json({}, { headers: { "X-CSRF-Token": "late-u1-csrf" } })
      })
    )
    withStubbedWebLocks(() => setAccessToken(`${tokenFor("u1")}-rotated`))

    await expect(http.get("/locations")).rejects.toMatchObject({ status: 401 })

    expect(getCsrfToken()).toBe("u2-csrf")
    expect(getAccessToken()).toBe(tokenFor("u2"))
  })

  it("retries in the group the request was sent to after a group switch", async () => {
    setAccessToken("expired")
    setCurrentGroupSlug("household")
    const targets: string[] = []
    const record = (slug: string) =>
      msw.post(api(`/g/${slug}/locations`), () => {
        targets.push(slug)
        if (targets.length === 1) return HttpResponse.json(null, { status: 401 })
        return HttpResponse.json({ ok: true })
      })
    server.use(
      record("household"),
      record("office"),
      msw.post(api("/auth/refresh"), () => {
        setCurrentGroupSlug("office")
        return HttpResponse.json({ access_token: "fresh" })
      })
    )

    await http.post("/locations", { name: "Garage" })

    expect(targets).toEqual(["household", "household"])
  })

  it("does not retry a request as another user who signed in meanwhile", async () => {
    const tokenFor = (userId: string) => `h.${btoa(JSON.stringify({ user_id: userId }))}.s`
    setAccessToken(tokenFor("u1"))
    setCurrentGroupSlug("household")
    const navigate = vi.fn()
    setNavigateToLogin(navigate)
    let attempts = 0
    server.use(
      msw.post(api("/g/household/locations"), () => {
        attempts++
        return HttpResponse.json(null, { status: 401 })
      }),
      msw.post(api("/auth/refresh"), () => HttpResponse.json({ access_token: tokenFor("u2") }))
    )

    await expect(http.post("/locations", { name: "Garage" })).rejects.toMatchObject({ status: 401 })

    expect(attempts).toBe(1)
    // The other user's session stays.
    expect(getAccessToken()).toBe(tokenFor("u2"))
    expect(navigate).not.toHaveBeenCalled()
  })

  it("does not take a peer's token that belongs to another user", async () => {
    const tokenFor = (userId: string) => `h.${btoa(JSON.stringify({ user_id: userId }))}.s`
    setAccessToken(tokenFor("u1"))
    setCurrentGroupSlug("household")
    const navigate = vi.fn()
    setNavigateToLogin(navigate)
    server.use(
      msw.get(api("/g/household/locations"), () => HttpResponse.json(null, { status: 401 })),
      msw.post(api("/auth/refresh"), () => {
        setAccessToken(tokenFor("u2"))
        return HttpResponse.text("Refresh token expired or revoked", { status: 401 })
      })
    )

    await expect(http.get("/locations")).rejects.toBeInstanceOf(HttpError)
    expect(navigate).toHaveBeenCalledOnce()
  })

  // Without the API — an older browser — the behavior is what it was: a
  // per-tab refresh, and the race stays possible.
  it("falls back to a plain refresh where Web Locks is unavailable", async () => {
    setAccessToken("expired")
    setCurrentGroupSlug("household")
    let refreshCalls = 0
    let attempts = 0
    server.use(
      msw.get(api("/g/household/locations"), () => {
        attempts++
        if (attempts === 1) return HttpResponse.json(null, { status: 401 })
        return HttpResponse.json({ ok: "no-locks" })
      }),
      msw.post(api("/auth/refresh"), () => {
        refreshCalls++
        return HttpResponse.json({ access_token: "fresh" })
      })
    )
    expect((navigator as { locks?: unknown }).locks).toBeUndefined()

    const res = await http.get<{ ok: string }>("/locations")

    expect(res.ok).toBe("no-locks")
    expect(refreshCalls).toBe(1)
  })
})

// withStubbedWebLocks installs a navigator.locks whose request() runs
// beforeCallback first, so a test can say what a peer tab did while this one
// was queued. jsdom ships no Web Locks, so the global beforeEach clears it
// again rather than each caller restoring it.
function withStubbedWebLocks(beforeCallback: () => void) {
  Object.defineProperty(navigator, "locks", {
    configurable: true,
    value: {
      request: async <T>(_name: string, fn: () => Promise<T>): Promise<T> => {
        beforeCallback()
        return fn()
      },
    },
  })
}

describe("impersonation auto-expiry (#1757)", () => {
  it("a 401 with a return-slot set recovers via POST /admin/impersonation/end, not /auth/refresh", async () => {
    setAccessToken("expired-impersonation-token")
    setImpersonationReturn({ targetUserId: "t1" })
    let refreshCalls = 0
    let endCalls = 0
    server.use(
      msw.get(api("/groups"), () => HttpResponse.json(null, { status: 401 })),
      msw.post(api("/auth/refresh"), () => {
        refreshCalls++
        return HttpResponse.json({ access_token: "fresh" })
      }),
      msw.post(api("/admin/impersonation/end"), () => {
        endCalls++
        return HttpResponse.json({ access_token: "admin-token", csrf_token: "admin-csrf" })
      })
    )
    const redirect = vi.fn()
    setHardRedirect(redirect)

    await expect(http.get("/groups")).rejects.toBeInstanceOf(HttpError)

    expect(endCalls).toBe(1)
    expect(refreshCalls).toBe(0)
    // The operator's restored BACK-OFFICE tokens land in back-office
    // storage (Phase 5/6 #1785). The stale impersonation TENANT session is
    // torn down (#1968): leaving the now-blacklisted imp token in tenant
    // storage made the /admin/* page we redirect to boot the global tenant
    // AuthProvider into a /auth/me 401 → tenant /login "session expired"
    // bounce, hijacking the intended return to the admin panel. The
    // return-slot is cleared and the browser hard-redirects to the
    // impersonated user's admin detail page.
    expect(getBackofficeAccessToken()).toBe("admin-token")
    expect(getAccessToken()).toBeNull()
    expect(getImpersonationReturn()).toBeNull()
    expect(redirect).toHaveBeenCalledWith("/admin/users/t1")
  })

  it("when the end call fails: clears auth and redirects to /login", async () => {
    setAccessToken("expired-impersonation-token")
    setImpersonationReturn({ targetUserId: "t1" })
    server.use(
      msw.get(api("/groups"), () => HttpResponse.json(null, { status: 401 })),
      msw.post(api("/admin/impersonation/end"), () => HttpResponse.json(null, { status: 500 }))
    )
    const navigate = vi.fn()
    setNavigateToLogin(navigate)
    setHardRedirect(vi.fn())

    await expect(http.get("/groups")).rejects.toBeInstanceOf(HttpError)

    expect(getAccessToken()).toBeNull()
    expect(getImpersonationReturn()).toBeNull()
    expect(navigate).toHaveBeenCalledOnce()
  })

  it("when the end call 200s without an access_token: clears auth and redirects to /login", async () => {
    setAccessToken("expired-impersonation-token")
    setImpersonationReturn({ targetUserId: "t1" })
    server.use(
      msw.get(api("/groups"), () => HttpResponse.json(null, { status: 401 })),
      // A 2xx that lacks `access_token` cannot restore the admin session —
      // it must take the same terminal fallback as the non-ok branch
      // rather than falling through as "success" into a reload/401 loop.
      msw.post(api("/admin/impersonation/end"), () => HttpResponse.json({}))
    )
    const navigate = vi.fn()
    setNavigateToLogin(navigate)
    const redirect = vi.fn()
    setHardRedirect(redirect)

    await expect(http.get("/groups")).rejects.toBeInstanceOf(HttpError)

    // The expired impersonation token is gone (cleared via clearAuth,
    // which also drops the return-slot), and there is no hard-redirect
    // into a tokenless session — just the /login bounce.
    expect(getAccessToken()).toBeNull()
    expect(getImpersonationReturn()).toBeNull()
    expect(redirect).not.toHaveBeenCalled()
    expect(navigate).toHaveBeenCalledOnce()
  })

  it("single-flight: concurrent 401s during impersonation share one POST /admin/impersonation/end", async () => {
    setAccessToken("expired-impersonation-token")
    setImpersonationReturn({ targetUserId: "t1" })
    let endCalls = 0
    server.use(
      msw.get(api("/groups"), () => HttpResponse.json(null, { status: 401 })),
      msw.get(api("/profile"), () => HttpResponse.json(null, { status: 401 })),
      msw.post(api("/admin/impersonation/end"), async () => {
        endCalls++
        // A small delay keeps the `end` call in-flight while the second
        // 401 lands, so both requests observe the same shared promise.
        await new Promise((r) => setTimeout(r, 20))
        return HttpResponse.json({ access_token: "admin-token", csrf_token: "admin-csrf" })
      })
    )
    setHardRedirect(vi.fn())

    // Both requests 401 while the return-slot is set; the impersonation-end
    // single-flight must dedup them into a single backend `end` call.
    const results = await Promise.allSettled([http.get("/groups"), http.get("/profile")])

    expect(results.every((r) => r.status === "rejected")).toBe(true)
    expect(endCalls).toBe(1)
  })
})

// #3026: both logout handlers blacklist the access token before they revoke
// the refresh token, so a request that carried the old token can get a 401
// while the refresh cookie still works. A refresh then signed the user back in.
describe("sign-out (#3026)", () => {
  it("a tenant 401 during a sign-out does not refresh, navigate or clear auth", async () => {
    setAccessToken("old")
    const refresh = vi.fn()
    const navigate = vi.fn()
    setNavigateToLogin(navigate)
    server.use(
      msw.get(api("/auth/me"), () => HttpResponse.json({ error: "revoked" }, { status: 401 })),
      msw.post(api("/auth/refresh"), () => {
        refresh()
        return HttpResponse.json({ access_token: "fresh" })
      })
    )

    await withSignOut("tenant", async () => {
      await expect(http.get("/auth/me")).rejects.toMatchObject({ status: 401 })
    })

    expect(refresh).not.toHaveBeenCalled()
    expect(navigate).not.toHaveBeenCalled()
    // Clearing the credentials is the sign-out's job.
    expect(getAccessToken()).toBe("old")
  })

  it("an impersonation session's 401 during a sign-out does not call /admin/impersonation/end", async () => {
    setAccessToken("imp-token")
    setImpersonationReturn({ targetUserId: "t1" })
    const end = vi.fn()
    const redirect = vi.fn()
    setHardRedirect(redirect)
    server.use(
      msw.get(api("/groups"), () => HttpResponse.json(null, { status: 401 })),
      msw.post(api("/admin/impersonation/end"), () => {
        end()
        return HttpResponse.json({ access_token: "admin-token" })
      })
    )

    await withSignOut("tenant", async () => {
      await expect(http.get("/groups")).rejects.toMatchObject({ status: 401 })
    })

    expect(end).not.toHaveBeenCalled()
    expect(redirect).not.toHaveBeenCalled()
  })

  it("a back-office 401 during a back-office sign-out does not refresh", async () => {
    setBackofficeAccessToken("old-bo")
    const refresh = vi.fn()
    server.use(
      msw.get(api("/backoffice/auth/me"), () => HttpResponse.json(null, { status: 401 })),
      msw.post(api("/backoffice/auth/refresh"), () => {
        refresh()
        return HttpResponse.json({ access_token: "fresh-bo" })
      })
    )

    await withSignOut("backoffice", async () => {
      await expect(http.get("/backoffice/auth/me")).rejects.toMatchObject({ status: 401 })
    })

    expect(refresh).not.toHaveBeenCalled()
    expect(getBackofficeAccessToken()).toBe("old-bo")
  })

  it("a sign-out on one plane leaves the other plane's refresh alone", async () => {
    setBackofficeAccessToken("expired-bo")
    let attempt = 0
    server.use(
      msw.get(api("/backoffice/auth/me"), () => {
        attempt++
        if (attempt === 1) return HttpResponse.json(null, { status: 401 })
        return HttpResponse.json({ id: "op" })
      }),
      msw.post(api("/backoffice/auth/refresh"), () =>
        HttpResponse.json({ access_token: "fresh-bo" })
      )
    )

    await withSignOut("tenant", async () => {
      await expect(http.get("/backoffice/auth/me")).resolves.toEqual({ id: "op" })
    })

    expect(getBackofficeAccessToken()).toBe("fresh-bo")
  })

  it("refreshes again once the sign-out has settled, also after it failed", async () => {
    setAccessToken("expired")
    setCurrentGroupSlug("household")
    let attempt = 0
    server.use(
      msw.get(api("/g/household/commodities"), () => {
        attempt++
        if (attempt === 1) return HttpResponse.json(null, { status: 401 })
        return HttpResponse.json({ data: [] })
      }),
      msw.post(api("/auth/refresh"), () => HttpResponse.json({ access_token: "fresh" }))
    )

    await expect(
      withSignOut("tenant", async () => {
        throw new Error("logout failed")
      })
    ).rejects.toThrow("logout failed")

    await expect(http.get("/commodities")).resolves.toEqual({ data: [] })
    expect(getAccessToken()).toBe("fresh")
  })

  it("waits for a refresh already in flight, so the logout carries the newest token", async () => {
    setAccessToken("expired")
    setCurrentGroupSlug("household")
    let releaseRefresh!: () => void
    const refreshHeld = new Promise<void>((resolve) => {
      releaseRefresh = resolve
    })
    let refreshStarted!: () => void
    const refreshSeen = new Promise<void>((resolve) => {
      refreshStarted = resolve
    })
    let attempt = 0
    server.use(
      msw.get(api("/g/household/commodities"), () => {
        attempt++
        if (attempt === 1) return HttpResponse.json(null, { status: 401 })
        return HttpResponse.json({ data: [] })
      }),
      msw.post(api("/auth/refresh"), async () => {
        refreshStarted()
        await refreshHeld
        return HttpResponse.json({ access_token: "fresh" })
      })
    )

    const pending = http.get("/commodities")
    await refreshSeen
    const tokensSeenBySignOut: (string | null)[] = []
    const signOut = withSignOut("tenant", async () => {
      tokensSeenBySignOut.push(getAccessToken())
    })
    // The sign-out must not start before the refresh has finished.
    await new Promise((resolve) => setTimeout(resolve, 20))
    expect(tokensSeenBySignOut).toEqual([])

    releaseRefresh()
    await signOut
    await pending

    expect(tokensSeenBySignOut).toEqual(["fresh"])
  })
})
