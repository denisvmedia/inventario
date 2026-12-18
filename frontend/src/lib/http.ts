// Tiny fetch wrapper used by every feature slice via TanStack Query.
//
// Behaviors (see issue #1403):
//   - JSON:API content type
//   - Bearer + CSRF
//   - Group-scoped URL rewriting (/api/v1/<resource> → /api/v1/g/{slug}/<resource>)
//   - 401 → access-token refresh via httpOnly refresh cookie, with single-flight
//     deduplication; on refresh failure, clear auth and redirect to /login
//   - Surfaces non-2xx as `HttpError` so React Query can react via onError
//
// Plane-awareness (#1785 Phase 6): the back-office and tenant auth planes
// are separately credentialed — see features/backoffice/auth/storage.ts.
// `isBackofficePath` routes each request to its plane's token, CSRF, and
// refresh endpoint without callers having to think about it.
import {
  clearAuth,
  getAccessToken,
  getCsrfToken,
  getImpersonationReturn,
  setAccessToken,
  setCsrfToken,
  tokenIdentity,
} from "./auth-storage"
import {
  clearBackofficeAuth,
  getBackofficeAccessToken,
  getBackofficeCsrfToken,
  setBackofficeAccessToken,
  setBackofficeCsrfToken,
} from "@/features/backoffice/auth/storage"
import { getCurrentGroupSlug } from "./group-context"
import { hardRedirect, navigateToLogin, navigateToMaintenance } from "./navigation"

const BASE_URL = "/api/v1"

// Resource prefixes that live under /g/{slug}/ when a group is active. Order
// matters: more specific prefixes (e.g. `/commodities/values`) before the
// shorter ones (`/commodities`) so the longer match wins via array order.
const GROUP_SCOPED_PREFIXES = [
  "/commodities/values",
  "/locations",
  "/areas",
  "/commodities",
  "/files",
  "/exports",
  "/tags",
  // The group's item types (#2802).
  "/item-types",
  // The group's custom fields (#2803).
  "/custom-fields",
  // /loans and /loans/counts (#1452). The per-commodity loan paths are
  // rewritten via the /commodities prefix above; this entry handles the
  // group-wide /lent surface + the bulk-counts endpoint.
  "/loans",
  // /services and /services/counts (#1508). Same shape as /loans —
  // per-commodity service paths ride the /commodities prefix; the
  // group-wide "in-service" surface uses these entries.
  "/services",
  // /maintenance (#1368). Per-commodity maintenance paths ride the
  // /commodities prefix above; this entry handles the group-wide
  // /maintenance surface plus the per-row PATCH / DELETE / done
  // endpoints mounted at /g/{slug}/maintenance/{id}*.
  "/maintenance",
  // Item reminders (#2805): per-commodity paths ride /commodities; these
  // cover the per-row PATCH / DELETE and the group-wide Upcoming list.
  "/reminders",
  "/upcoming",
  // The group's sellers (#2804).
  "/sellers",
  "/upload-slots",
  "/uploads",
  "/settings",
  "/search",
  "/storage-usage",
  "/saved-views",
  // /trash: the Trash lists, restore, delete for good, and DELETE
  // /trash to empty it.
  "/trash",
  // /drafts: unfinished items saved on the server (#2812).
  "/drafts",
  // /intake: batches of dropped files the AI scan reads (#2810).
  "/intake",
  // /inbox and /inbox/count: the records that still need attention (#2794).
  "/inbox",
] as const

// Auth endpoints where a 401 is an application-level error (bad credentials,
// invalid refresh token) rather than a session-expiry event — never trigger a
// refresh-and-retry loop on these. Both planes' login + refresh paths are
// listed: the BE rejects malformed credentials with 401 and we want the
// FE to surface the actual error body rather than re-fire a doomed refresh.
const NON_REFRESHABLE_AUTH_PATHS = new Set([
  "/auth/login",
  "/auth/login/mfa",
  "/auth/register",
  "/auth/refresh",
  "/backoffice/auth/login",
  "/backoffice/auth/login/mfa",
  "/backoffice/auth/refresh",
])

// Routes the user might already be on when a 401 fires; redirecting from them
// would either be a no-op (already at /login) or interrupt a flow that
// intentionally allows unauthenticated access. The `/backoffice/login` entry
// keeps the back-office plane from refresh-bouncing while an operator is
// already on the back-office login screen (mirrors the tenant `/login`).
const PUBLIC_PATHS = [
  "/login",
  "/register",
  "/verify-email",
  "/resend-verification",
  "/reset-password",
  "/magic-link",
  "/invite",
  "/backoffice/login",
]

// Path → auth plane. A path belongs to the back-office plane iff it lives
// under /admin/* (gated by RequireBackofficeAuth since Phase 3) or the
// /backoffice/* subtree itself. Everything else uses the tenant plane.
function isBackofficePath(path: string): boolean {
  return (
    path === "/admin" ||
    path.startsWith("/admin/") ||
    path === "/backoffice" ||
    path.startsWith("/backoffice/")
  )
}

const MUTATING_METHODS = new Set(["POST", "PUT", "PATCH", "DELETE"])

export type HttpMethod = "GET" | "POST" | "PUT" | "PATCH" | "DELETE"

export interface HttpRequestInit {
  method?: HttpMethod
  // JSON-serializable body. For GET/HEAD it is ignored.
  body?: unknown
  // Extra headers — merged after the wrapper's defaults.
  headers?: Record<string, string>
  // Forwarded to fetch — TanStack Query passes its own AbortSignal here.
  signal?: AbortSignal
  // Skip the /g/{slug}/ rewrite even if a group is active (for explicit
  // cross-group lookups; rare).
  skipGroupRewrite?: boolean
  // The group a group-scoped path goes to. Unset, it is the group active
  // when the request is sent. A form that sends several requests for one
  // action names the group it opened in, so a group switch in between does
  // not send the later ones to another group.
  group?: string
  // Skip the 401 → refresh → retry dance. The wrapper sets this on its own
  // refresh request; callers normally never set it.
  skipAuthRefresh?: boolean
  // Tag for /auth/me probes. "background" 401s do not clear auth or redirect;
  // "user-initiated" follows the normal flow. Default is "user-initiated".
  authCheck?: "background" | "user-initiated"
}

// InGroup is the option of an API function that can send its request to a
// named group instead of the current one.
export type InGroup = Pick<HttpRequestInit, "group">

export interface HttpResponse<T> {
  data: T
  response: Response
  status: number
}

export class HttpError extends Error {
  readonly status: number
  readonly url: string
  readonly data: unknown

  constructor(message: string, status: number, url: string, data: unknown) {
    super(message)
    this.name = "HttpError"
    this.status = status
    this.url = url
    this.data = data
  }
}

// A request that never reached the server: offline, DNS failure, a dropped
// connection. fetch rejects with a bare TypeError, which carries no status and
// slipped past every `instanceof HttpError` guard — including the global error
// toast, so a network drop rendered as an empty list (#2098).
//
// Status 0 is what browsers already use for "no response", so existing status
// checks read it as "not a success" rather than tripping over undefined.
export class NetworkError extends HttpError {
  constructor(url: string, cause: unknown) {
    super("Network request failed", 0, url, undefined)
    this.name = "NetworkError"
    this.cause = cause
  }
}

// An AbortError is the caller cancelling, not a failure to reach the server,
// so it passes through untouched — turning it into a NetworkError would toast
// on every navigation that cancels an in-flight query.
async function fetchOrNetworkError(url: string, init: RequestInit): Promise<Response> {
  try {
    return await fetch(url, init)
  } catch (err) {
    if (err instanceof DOMException && err.name === "AbortError") throw err
    throw new NetworkError(url, err)
  }
}

interface RefreshResponse {
  access_token?: string
  csrf_token?: string
}

// Single-flight refresh: concurrent 401s wait on the same in-flight refresh
// promise so the backend sees one /auth/refresh call, not N. One slot per
// plane — a back-office refresh in flight must not block (or be deduped by)
// a tenant refresh.
let refreshInFlight: Promise<string> | null = null
let backofficeRefreshInFlight: Promise<string> | null = null

// Single-flight impersonation-expiry recovery: 401s that overlap the
// in-flight `end` call's window all wait on the same promise, so the
// backend sees one POST /admin/impersonation/end per in-flight burst rather
// than one per concurrent 401. This dedups requests that overlap the
// in-flight window — it does NOT dedup a request that arrives in the gap
// between the `end` succeeding and the browser navigating away; that gap is
// closed by the hard-redirect tearing the page down, not by this guard.
let impersonationEndInFlight: Promise<void> | null = null

// Sign-outs in progress, per plane (#3026). Both logout handlers put the
// access token on the blacklist before they revoke the refresh token, so a
// request that carried the old token can get a 401 while the refresh cookie
// still works. Answering that 401 with a refresh started a new session right
// after the sign-out. While a plane's count is above zero, a 401 on that
// plane ends in the error (see handle401).
const signOutsInFlight: Record<AuthPlane, number> = { tenant: 0, backoffice: 0 }

// The /admin/impersonation/end path — kept as a constant so handle401 can
// recognise (and skip recovery for) the `end` call itself.
const IMPERSONATION_END_PATH = "/admin/impersonation/end"

// The /admin/impersonation/current probe — paired with the `end` path below
// as the two impersonation self-service endpoints (see usesImpersonationCredential).
const IMPERSONATION_CURRENT_PATH = "/admin/impersonation/current"

// usesImpersonationCredential reports whether a request must be credentialed
// from the TENANT plane (the impersonation access token) rather than the
// back-office plane, despite living under /admin/* (which isBackofficePath
// otherwise routes to the back-office token).
//
// The two impersonation self-service endpoints are reachable from INSIDE an
// impersonated tenant session, where the live credential is the imp token (a
// tenant JWT carrying `imp=true`) that startImpersonation parked in tenant
// storage — NOT the operator's back-office token, which also still sits in
// back-office storage. The BE keys BOTH endpoints off that `imp=true` claim:
//   - GET  /admin/impersonation/current reports active=true ONLY for the imp
//     token; RequireBackofficeAuthOrImpersonating dispatches a back-office
//     token to its own branch, where currentImpersonation returns active=false
//     (so the banner would never render — the #1968 bug),
//   - POST /admin/impersonation/end self-validates the imp token off the
//     Authorization header and 401s a back-office token outright.
// So while a session is active these must carry the tenant token + tenant
// CSRF. The persisted return slot is the "session active" signal — the same
// one handle401 uses to route impersonation auto-expiry recovery, and the
// same credential pair (tenant access + tenant CSRF) recoverFromImpersonationExpiry
// sends on its manual `end` fetch.
function usesImpersonationCredential(path: string): boolean {
  return (
    (path === IMPERSONATION_CURRENT_PATH || path === IMPERSONATION_END_PATH) &&
    getImpersonationReturn() !== null
  )
}

export type AuthPlane = "tenant" | "backoffice"

// credentialPlane is the plane whose access token and CSRF token a request
// carries: the path's own plane, except for the impersonation self-service
// endpoints during a session (see usesImpersonationCredential).
function credentialPlane(path: string): AuthPlane {
  return isBackofficePath(path) && !usesImpersonationCredential(path) ? "backoffice" : "tenant"
}

function applyGroupRewrite(path: string, group?: string): string {
  const slug = group || getCurrentGroupSlug()
  if (!slug) {
    if (import.meta.env.DEV) {
      for (const prefix of GROUP_SCOPED_PREFIXES) {
        if (path.startsWith(prefix)) {
          console.warn(
            `[http] group-scoped request ${path} issued from a non-group route — ` +
              "no /g/{slug}/ in the URL; backend will likely 404."
          )
          break
        }
      }
    }
    return path
  }
  for (const prefix of GROUP_SCOPED_PREFIXES) {
    if (path === prefix || path.startsWith(`${prefix}/`) || path.startsWith(`${prefix}?`)) {
      return `/g/${encodeURIComponent(slug)}${path}`
    }
  }
  return path
}

function buildUrl(path: string, skipGroupRewrite: boolean | undefined, group?: string): string {
  // Accept either a path ("/commodities") or a full /api/v1-prefixed URL
  // (rare, used by tests and by the refresh helper). Strip the prefix so we
  // operate on the canonical short form throughout the rewrite logic.
  let normalized = path.startsWith(BASE_URL) ? path.slice(BASE_URL.length) : path
  if (!normalized.startsWith("/")) normalized = `/${normalized}`
  const rewritten = skipGroupRewrite ? normalized : applyGroupRewrite(normalized, group)
  return `${BASE_URL}${rewritten}`
}

// groupScopedPath returns path as a request sent now would address it: under
// /g/{slug}/ for the group active at this moment, when the path is group
// scoped. An action that sends several requests reads it once and sends each
// of them there with skipGroupRewrite, so a group switch in between does not
// send the later ones to another group.
export function groupScopedPath(path: string): string {
  return buildUrl(path, false).slice(BASE_URL.length)
}

function buildHeaders(method: HttpMethod, path: string, init: HttpRequestInit): Headers {
  const headers = new Headers({
    Accept: "application/vnd.api+json",
  })
  if (init.body !== undefined && method !== "GET" && !(init.body instanceof FormData)) {
    // FormData uploads (multipart) need the browser-generated
    // `multipart/form-data; boundary=...` header — overriding it with
    // application/vnd.api+json strips the boundary and the request
    // arrives at the BE empty.
    headers.set("Content-Type", "application/vnd.api+json")
  }
  // While an impersonation session is active the two impersonation
  // self-service endpoints are credentialed from the tenant plane (the imp
  // token), not the back-office plane — see usesImpersonationCredential. This
  // flips both the Authorization bearer and the CSRF token below to the
  // tenant pair for those requests.
  const backoffice = credentialPlane(path) === "backoffice"
  const accessToken = backoffice ? getBackofficeAccessToken() : getAccessToken()
  if (accessToken) {
    headers.set("Authorization", `Bearer ${accessToken}`)
  }
  if (MUTATING_METHODS.has(method)) {
    const csrf = backoffice ? getBackofficeCsrfToken() : getCsrfToken()
    if (csrf) headers.set("X-CSRF-Token", csrf)
  }
  if (init.authCheck === "user-initiated") {
    headers.set("X-Auth-Check", "user-initiated")
  }
  if (init.headers) {
    for (const [k, v] of Object.entries(init.headers)) {
      headers.set(k, v)
    }
  }
  return headers
}

async function parseBody(response: Response): Promise<unknown> {
  if (response.status === 204) return null
  const ctype = response.headers.get("content-type") ?? ""
  if (ctype.includes("json")) {
    const text = await response.text()
    if (!text) return null
    try {
      return JSON.parse(text)
    } catch {
      // A json content-type over a truncated or non-JSON body — a proxy error
      // page, a cut connection. Throwing a SyntaxError here escapes as
      // something that is not an HttpError, which skips the 503 maintenance
      // bounce and the HttpError throw below it (#2127). The raw text is a
      // worse body but a recoverable one.
      return text
    }
  }
  return await response.text()
}

// hasTypedProductError checks the response body for a JSON:API errors[]
// entry carrying a typed feature-namespaced code
// (e.g. `commodity_scan.provider_disabled`). Those are product-level
// errors riding on 503 by BE convention (#1720), distinct from "the
// whole API is down" — the feature handler maps them to an inline
// banner, so the global 503 → /maintenance bounce in performRequest
// must skip them.
//
// A code is considered "typed" when it contains a dot — every typed BE
// error code is `<feature>.<reason>`. Untyped server errors (plain
// "internal server error" string bodies, JSON:API "Service Unavailable"
// titles) keep the maintenance bounce.
function hasTypedProductError(body: unknown): boolean {
  if (body === null || typeof body !== "object") return false
  const errors = (body as { errors?: unknown }).errors
  if (!Array.isArray(errors)) return false
  return errors.some((e) => {
    if (e === null || typeof e !== "object") return false
    const code = (e as { code?: unknown }).code
    return typeof code === "string" && code.includes(".")
  })
}

// Names of the cross-tab locks, one per plane. Tabs share one access token in
// localStorage, so on a simultaneous expiry two of them present the same
// refresh cookie. The first rotates and revokes that row; the second is then
// replaying a revoked row, which reuse detection treats as theft and answers
// by revoking every session the user has — both tabs land on /login (#2166,
// #967 H4). The planes have separate cookies, so they have separate locks.
const AUTH_REFRESH_LOCKS: Record<AuthPlane, string> = {
  tenant: "inventario-auth-refresh",
  backoffice: "inventario-backoffice-auth-refresh",
}

// withAuthRefreshLock serializes a plane's refresh and sign-out across tabs.
//
// Web Locks is the primitive that actually serializes. BroadcastChannel can
// only announce a result, which does not help: by the time the first tab has
// something to announce, the second has already sent its request. Where the
// API is missing the behavior is what it was before — per-tab single-flight,
// and the race stays possible.
async function withAuthRefreshLock<T>(plane: AuthPlane, fn: () => Promise<T>): Promise<T> {
  const locks = webLocks()
  if (!locks) return fn()
  return locks.request(AUTH_REFRESH_LOCKS[plane], fn) as Promise<T>
}

// webLocks is undefined outside a secure context, so on a server reached
// over plain HTTP tabs cannot serialize their refreshes.
function webLocks(): LockManager | undefined {
  return typeof navigator === "undefined" ? undefined : navigator.locks
}

// How long restoreCsrfToken waits for /auth/me. A refresh in flight holds up
// a sign-out, so a server that does not answer must not hold it for long.
const CSRF_READ_TIMEOUT_MS = 2000

// restoreCsrfToken reads the user's current CSRF token from /auth/me. Each
// tab keeps its own CSRF token (sessionStorage) and a refresh brings a new
// one, so a tab that takes a peer's access token instead of refreshing can
// hold one that has expired. A failed or late read keeps the token it has,
// and so does a sign-in that stored its own token during the read.
async function restoreCsrfToken(accessToken: string): Promise<void> {
  const csrfBefore = getCsrfToken()
  try {
    const response = await fetch(`${BASE_URL}/auth/me`, {
      credentials: "include",
      headers: { Accept: "application/json", Authorization: `Bearer ${accessToken}` },
      cache: "no-store",
      signal: AbortSignal.timeout(CSRF_READ_TIMEOUT_MS),
    })
    const csrf = response.ok ? response.headers.get("X-CSRF-Token") : null
    const sameUser = tokenIdentity(getAccessToken()) === tokenIdentity(accessToken)
    if (csrf && sameUser && getCsrfToken() === csrfBefore) setCsrfToken(csrf)
  } catch {
    // Offline, or no answer in time: the retried request reports the failure.
  }
}

// How often and how many times a tab without Web Locks looks for a peer's
// token after its own refresh was refused. The peer's response is already
// on its way, so a short wait is enough.
const PEER_TOKEN_POLL_MS = 50
const PEER_TOKEN_POLLS = 10

// peerTokenSince resolves to the access token another tab stored for the
// same user since tokenBefore was read, or null when none arrives in time
// or the peer signed out.
async function peerTokenSince(tokenBefore: string | null): Promise<string | null> {
  for (let i = 0; ; i++) {
    const current = getAccessToken()
    if (current && current !== tokenBefore) {
      const sameUser = !tokenBefore || tokenIdentity(current) === tokenIdentity(tokenBefore)
      return sameUser ? current : null
    }
    if (tokenBefore && !current) return null
    if (i >= PEER_TOKEN_POLLS) return null
    await new Promise((resolve) => setTimeout(resolve, PEER_TOKEN_POLL_MS))
  }
}

// What a refresh does after it waited for the lock, given the access token it
// saw before queueing and the one stored now.
//   - "signed-out": a peer tab signed out (or its refresh failed) meanwhile.
//     The refresh cookie may still be valid if the logout request did not get
//     through, and sending it would bring the session back, so this tab stops.
//   - "adopt": a peer rotated meanwhile. Our cookie is the one it revoked, so
//     sending it is the replay that would end every session. Adopt instead.
//   - "refresh": nothing changed; refresh as usual.
function afterRefreshLock(
  tokenBeforeLock: string | null,
  current: string | null
): "signed-out" | "adopt" | "refresh" {
  if (tokenBeforeLock && !current) return "signed-out"
  if (current && current !== tokenBeforeLock) return "adopt"
  return "refresh"
}

async function refreshAccessToken(): Promise<string> {
  if (refreshInFlight) return refreshInFlight
  // Read before queueing for the lock: if it has changed by the time we hold
  // the lock, a peer tab rotated while we waited.
  const tokenBeforeLock = getAccessToken()
  refreshInFlight = withAuthRefreshLock("tenant", async () => {
    const url = `${BASE_URL}/auth/refresh`
    const current = getAccessToken()
    switch (afterRefreshLock(tokenBeforeLock, current)) {
      case "signed-out":
        throw new HttpError("Signed out in another tab", 401, url, null)
      case "adopt":
        await restoreCsrfToken(current as string)
        return current as string
      case "refresh":
        break
    }

    const response = await fetch(url, {
      method: "POST",
      credentials: "include",
      headers: { "Content-Type": "application/json", Accept: "application/json" },
      body: "{}",
      // Match the performRequest contract — no browser HTTP cache for
      // API traffic; React Query owns the freshness layer above.
      cache: "no-store",
    })
    if (!response.ok) {
      // Without Web Locks two tabs can rotate one cookie at the same time.
      // The server keeps the rotation that stored its token first and
      // refuses the other, though the session is still live, so this tab
      // takes the token its peer stores rather than signing out.
      if (response.status === 401 && !webLocks()) {
        const peerToken = await peerTokenSince(tokenBeforeLock)
        if (peerToken) {
          await restoreCsrfToken(peerToken)
          return peerToken
        }
      }
      throw new HttpError(
        `Refresh failed with ${response.status}`,
        response.status,
        url,
        await parseBody(response).catch(() => null)
      )
    }
    const payload = (await response.json()) as RefreshResponse
    if (!payload.access_token) {
      throw new HttpError("Refresh returned no access_token", response.status, url, payload)
    }
    setAccessToken(payload.access_token)
    if (payload.csrf_token) {
      setCsrfToken(payload.csrf_token)
    }
    return payload.access_token
  })
  try {
    return await refreshInFlight
  } finally {
    refreshInFlight = null
  }
}

// refreshBackofficeAccessToken mirrors refreshAccessToken for the back-office
// plane (#1785 Phase 6). The two planes share zero state — separate httpOnly
// refresh cookies (rooted at /api/v1 vs /api/v1/backoffice), separate access
// tokens, separate CSRF tokens — so a 401 on /admin/* MUST hit
// /backoffice/auth/refresh and a 401 on a tenant path MUST hit
// /auth/refresh. The dispatcher in `handle401` picks the right one.
async function refreshBackofficeAccessToken(): Promise<string> {
  if (backofficeRefreshInFlight) return backofficeRefreshInFlight
  // The same cross-tab lock and checks as refreshAccessToken (#3034).
  const tokenBeforeLock = getBackofficeAccessToken()
  backofficeRefreshInFlight = withAuthRefreshLock("backoffice", async () => {
    const url = `${BASE_URL}/backoffice/auth/refresh`
    const current = getBackofficeAccessToken()
    switch (afterRefreshLock(tokenBeforeLock, current)) {
      case "signed-out":
        throw new HttpError("Signed out in another tab", 401, url, null)
      case "adopt":
        return current as string
      case "refresh":
        break
    }
    const response = await fetch(url, {
      method: "POST",
      credentials: "include",
      headers: { "Content-Type": "application/json", Accept: "application/json" },
      body: "{}",
      cache: "no-store",
    })
    if (!response.ok) {
      throw new HttpError(
        `Back-office refresh failed with ${response.status}`,
        response.status,
        url,
        await parseBody(response).catch(() => null)
      )
    }
    const payload = (await response.json()) as RefreshResponse
    if (!payload.access_token) {
      throw new HttpError(
        "Back-office refresh returned no access_token",
        response.status,
        url,
        payload
      )
    }
    setBackofficeAccessToken(payload.access_token)
    // The back-office BE rotates CSRF via the X-CSRF-Token header (read by
    // performRequest below); the JSON body does not always carry it, so the
    // header path is the source of truth. Keep this opportunistic assignment
    // for parity with refreshAccessToken — harmless when absent.
    const csrf = response.headers.get("X-CSRF-Token") ?? response.headers.get("x-csrf-token")
    if (csrf) setBackofficeCsrfToken(csrf)
    return payload.access_token
  })
  try {
    return await backofficeRefreshInFlight
  } finally {
    backofficeRefreshInFlight = null
  }
}

// withSignOut runs signOut, the call that ends the plane's session, and keeps
// the plane from refreshing until it settles (#3026). A refresh that is
// already running finishes first, so the logout carries the newest access
// token and refresh cookie, and those are what the server revokes.
//
// signOut then runs under the plane's cross-tab refresh lock (#3034). The
// server blacklists the access token before it revokes the refresh token, so
// a peer tab can get a 401 in between; its refresh queues behind the
// sign-out and runs after the logout response has deleted the cookie and
// signOut has cleared the stored token, so it sends nothing that could bring
// the session back or trip reuse detection. Waiting for this tab's own
// refresh first is what keeps the lock from deadlocking: that refresh holds
// it, and no new one starts here while the sign-out runs (see handle401).
export async function withSignOut<T>(plane: AuthPlane, signOut: () => Promise<T>): Promise<T> {
  signOutsInFlight[plane]++
  try {
    const refresh = plane === "backoffice" ? backofficeRefreshInFlight : refreshInFlight
    if (refresh) await refresh.catch(() => undefined)
    return await withAuthRefreshLock(plane, signOut)
  } finally {
    signOutsInFlight[plane]--
  }
}

interface ImpersonationEndResponse {
  access_token?: string
  csrf_token?: string
}

// Recovers the operator's back-office session when an impersonation
// access token has auto-expired (#1757; updated for #1785 Phase 5/6). The
// marker refresh cookie is a non-refreshable primitive, so the normal
// /auth/refresh path cannot help here — instead we call POST
// /admin/impersonation/end, which the BE deliberately tolerates being
// called with an EXPIRED impersonation token (it self-validates off the
// Authorization header + the httpOnly marker cookie).
//
// Phase 5 moved start/end onto the back-office plane, so the response is
// now a BackofficeLoginResponse: a fresh BACK-OFFICE access token + the
// rotated CSRF in the X-CSRF-Token header. We write through the
// back-office storage keys (not the tenant ones) so the next /admin/*
// request lands with the right credentials. We then clear the stale
// impersonated TENANT session (clearAuth, in the success branch below):
// the /admin/* page we hard-redirect to still boots the GLOBAL tenant
// AuthProvider, which would probe /auth/me with the now-blacklisted imp
// token — a user-initiated 401 that turns into a tenant /login "session
// expired" bounce, hijacking the intended return to the admin panel
// (#1968). Clearing it makes that boot probe a no-op so the operator lands
// on /admin/users/<target>.
//
// On failure the operator session is unrecoverable, so we clear BOTH
// planes and bounce to /backoffice/login. Either way this throws — the
// original request's promise must reject because the page is being
// replaced (mirrors refreshAccessToken's failure path). A raw `fetch`
// keeps lib/http.ts free of a layering inversion into features/admin
// (mirrors refreshAccessToken).
async function recoverFromImpersonationExpiry(url: string): Promise<never> {
  if (!impersonationEndInFlight) {
    impersonationEndInFlight = (async () => {
      const endUrl = `${BASE_URL}${IMPERSONATION_END_PATH}`
      const headers = new Headers({ Accept: "application/json" })
      // The expired impersonation token lives in TENANT storage — that's
      // the Authorization header the BE expects to self-validate. CSRF
      // also rides the tenant pair for this call.
      const accessToken = getAccessToken()
      if (accessToken) headers.set("Authorization", `Bearer ${accessToken}`)
      const csrf = getCsrfToken()
      if (csrf) headers.set("X-CSRF-Token", csrf)
      const response = await fetch(endUrl, {
        method: "POST",
        credentials: "include",
        cache: "no-store",
        headers,
      })
      if (!response.ok) {
        clearAuth()
        clearBackofficeAuth()
        if (shouldRedirectFromCurrentPath()) {
          navigateToLogin(currentReturnTo(), "session_expired", "backoffice")
        }
        throw new HttpError(
          `Impersonation-end recovery failed with ${response.status}`,
          response.status,
          endUrl,
          await parseBody(response).catch(() => null)
        )
      }
      const payload = (await response.json()) as ImpersonationEndResponse
      // A 2xx without an access token is a malformed response — it cannot
      // restore the operator session, so do the same terminal fallback as
      // the non-ok branch instead of falling through as "success" (which
      // would keep the expired impersonation token, clear the return slot,
      // and hard-redirect into a reload/401 loop). Mirrors the fail-fast
      // guards in startImpersonation / endImpersonation.
      if (!payload.access_token) {
        clearAuth()
        clearBackofficeAuth()
        if (shouldRedirectFromCurrentPath()) {
          navigateToLogin(currentReturnTo(), "session_expired", "backoffice")
        }
        throw new HttpError(
          "Impersonation-end recovery returned no access_token",
          response.status,
          endUrl,
          payload
        )
      }
      // Write the operator's restored credentials through the BACK-OFFICE
      // storage keys (Phase 5/6). The CSRF lands via the X-CSRF-Token
      // response header — read it explicitly here since this helper does
      // its own raw fetch and bypasses performRequest's header-rotation
      // path.
      setBackofficeAccessToken(payload.access_token)
      const newCsrf = response.headers.get("X-CSRF-Token") ?? response.headers.get("x-csrf-token")
      if (newCsrf) setBackofficeCsrfToken(newCsrf)
      // Read the return target BEFORE tearing down the tenant session
      // (clearAuth also clears the return slot). With no stored target,
      // fall back to the admin landing route.
      const targetUserId = getImpersonationReturn()?.targetUserId
      clearAuth()
      hardRedirect(
        targetUserId ? `/admin/users/${encodeURIComponent(targetUserId)}` : "/admin/tenants"
      )
    })()
  }
  try {
    await impersonationEndInFlight
  } finally {
    impersonationEndInFlight = null
  }
  // The page is being replaced — reject the original request's promise.
  throw new HttpError("Impersonation session ended", 401, url, null)
}

function shouldRedirectFromCurrentPath(): boolean {
  if (typeof window === "undefined") return false
  return !PUBLIC_PATHS.some((p) => window.location.pathname.startsWith(p))
}

function currentReturnTo(): string {
  if (typeof window === "undefined") return "/"
  return window.location.pathname + window.location.search
}

async function handle401(
  url: string,
  originalPath: string,
  init: HttpRequestInit,
  response: Response,
  sentToken: string | null
): Promise<HttpResponse<unknown>> {
  // Background /auth/me probes during boot must not clear auth or redirect —
  // the legacy frontend's behavior we want to preserve so the user is not
  // bounced to /login on a transient network blip during initial mount.
  if (
    init.authCheck === "background" &&
    (originalPath.startsWith("/auth/me") || originalPath.startsWith("/backoffice/auth/me"))
  ) {
    throw new HttpError("Unauthorized", 401, url, null)
  }
  // For login/register/refresh, a 401 is an application-level error (bad
  // credentials, invalid refresh token) — surface the body so callers can
  // render the actual server message instead of a generic "unauthorized".
  // This check runs BEFORE the impersonation-expiry branch below so that a
  // `skipAuthRefresh` request (including `endImpersonation` itself) always
  // deterministically bypasses impersonation recovery — it must never be
  // ambiguous which 401 path a refresh-opted-out request takes.
  if (NON_REFRESHABLE_AUTH_PATHS.has(originalPath) || init.skipAuthRefresh) {
    const data = await parseBody(response).catch(() => null)
    throw new HttpError("Unauthorized", 401, url, data)
  }
  // The plane this request was credentialed from is signing out (#3026), so
  // the 401 is the logout taking effect. A refresh here would start a new
  // session, and the impersonation recovery below would restore the
  // operator's. The sign-out clears the credentials itself.
  if (signOutsInFlight[credentialPlane(originalPath)] > 0) {
    const data = await parseBody(response).catch(() => null)
    throw new HttpError("Unauthorized", 401, url, data)
  }
  // Impersonation auto-expiry (#1757): if a return-slot is recorded the
  // browser is inside an impersonation session. When its short-lived
  // access token expires a normal /auth/refresh cannot help — the marker
  // refresh cookie is non-refreshable — so recover the admin session via
  // POST /admin/impersonation/end instead. The `skipAuthRefresh` /
  // non-refreshable check above already excludes the `end` call and any
  // refresh-opted-out request; the explicit `IMPERSONATION_END_PATH` guard
  // here is belt-and-suspenders in case `end` is ever issued without
  // `skipAuthRefresh`.
  //
  // This check stays plane-agnostic on purpose: an impersonation session
  // is a tenant-plane construct (the impersonated identity is a tenant
  // user), but the operator-side recovery via POST /admin/impersonation/end
  // restores the BACK-OFFICE plane (Phase 5 moved start/end onto the
  // back-office plane). The recovery helper writes back-office tokens
  // through `endImpersonation`, which is fine — the impersonated-tenant 401
  // and the back-office-plane recovery share the same upstream control flow.
  if (getImpersonationReturn() !== null && originalPath !== IMPERSONATION_END_PATH) {
    return recoverFromImpersonationExpiry(url)
  }
  const backoffice = isBackofficePath(originalPath)
  // Capture whether the plane that just 401'd actually had a session BEFORE
  // attempting refresh — the refresh failure path below clears the tokens,
  // so checking after would always be false.
  //
  // The bounce to the plane's login screen is only correct when there *was*
  // a session that expired. A tenant-only user touching a back-office-gated
  // path (e.g. `<ImpersonationProvider>` in the tenant Shell probing
  // /admin/impersonation/current after #1838 hardened /admin/* on the
  // back-office plane) has no back-office tokens at all — bouncing them to
  // /backoffice/login on every page render is a regression. Let those
  // callers' onError handle the 401 quietly instead.
  const hadBackofficeSession = !!getBackofficeAccessToken()
  const hadTenantSession = !!getAccessToken()
  try {
    if (backoffice) {
      await refreshBackofficeAccessToken()
    } else {
      await refreshAccessToken()
    }
  } catch (refreshErr) {
    if (backoffice) {
      clearBackofficeAuth()
      if (hadBackofficeSession && shouldRedirectFromCurrentPath()) {
        navigateToLogin(currentReturnTo(), "session_expired", "backoffice")
      }
    } else {
      clearAuth()
      if (hadTenantSession && shouldRedirectFromCurrentPath()) {
        navigateToLogin(currentReturnTo(), "session_expired")
      }
    }
    throw refreshErr instanceof HttpError
      ? refreshErr
      : new HttpError("Refresh failed", 401, url, refreshErr)
  }
  // Another account can have signed in since the request was sent, in
  // another tab. Its token must not carry this account's request.
  const token =
    credentialPlane(originalPath) === "backoffice" ? getBackofficeAccessToken() : getAccessToken()
  if (sentToken && tokenIdentity(token) !== tokenIdentity(sentToken)) {
    throw new HttpError("Signed in as another user", 401, url, null)
  }
  // Retry the URL the request was sent to: building it again would address
  // the group that is active now, which can have changed meanwhile.
  return performRequest(url.slice(BASE_URL.length), {
    ...init,
    skipGroupRewrite: true,
    skipAuthRefresh: true,
  })
}

async function performRequest<T = unknown>(
  path: string,
  init: HttpRequestInit
): Promise<HttpResponse<T>> {
  const method = (init.method ?? "GET") as HttpMethod
  const url = buildUrl(path, init.skipGroupRewrite, init.group)
  const headers = buildHeaders(method, path, init)
  const body =
    init.body === undefined || method === "GET"
      ? undefined
      : typeof init.body === "string" || init.body instanceof FormData
        ? init.body
        : JSON.stringify(init.body)
  const response = await fetchOrNetworkError(url, {
    method,
    headers,
    body,
    signal: init.signal,
    credentials: "include",
    // `no-store` bypasses the browser's HTTP cache for both reads and
    // writes. The backend doesn't set Cache-Control on JSON:API
    // responses, so without this WebKit's heuristic-freshness cache
    // serves stale GETs on `page.reload()` (#1650 / webkit e2e flake
    // matrix: tags usage, user-isolation, warranties). React Query
    // already owns the in-memory cache layer and handles invalidation,
    // so deferring HTTP caching entirely is the right contract — the
    // browser cache adds no value on top of it for API data, only
    // staleness bugs.
    cache: "no-store",
  })
  // Backend may rotate the CSRF token on any response — pick it up. The
  // rotated value lands in whichever plane the request belonged to so the
  // tenant and back-office CSRF tokens never bleed into each other (the BE
  // signs them with plane-specific keys; a swap would just cause the next
  // mutation to fail CSRF verification).
  const newCsrf = response.headers.get("X-CSRF-Token") ?? response.headers.get("x-csrf-token")
  if (newCsrf) {
    // The same plane buildHeaders used. A bare isBackofficePath here sent
    // the rotated token to back-office storage for impersonation
    // self-service calls, which go out on the tenant pair, so the rotation
    // landed in the plane that did not make the request (#2127).
    if (credentialPlane(path) === "backoffice") {
      setBackofficeCsrfToken(newCsrf)
    } else {
      setCsrfToken(newCsrf)
    }
  }

  if (response.status === 401) {
    const sentToken = headers.get("Authorization")?.replace(/^Bearer /, "") ?? null
    return (await handle401(url, path, init, response, sentToken)) as HttpResponse<T>
  }
  const data = (await parseBody(response)) as T
  if (response.status === 503) {
    // BE convention (#1542): a 503 means the API is in scheduled maintenance
    // or otherwise unreachable. Bounce the user to /maintenance with the
    // Retry-After + X-Maintenance-Status headers carried as URL params so a
    // refresh keeps showing the page. The actual HttpError still propagates
    // so any onError that wanted to react (e.g. revalidation queries) can.
    //
    // Exception (#1720 / #1835): some endpoints use 503 to carry a typed
    // product-level error (e.g. `commodity_scan.provider_disabled` when the
    // AI vision provider is intentionally turned off — a per-feature error,
    // not an infra outage). Those responses carry a JSON:API errors[].code
    // that the feature handler already maps to an inline banner; bouncing
    // the whole shell to /maintenance hides that banner. Skip the global
    // bounce when the response body looks like a typed product error.
    if (
      typeof window !== "undefined" &&
      !window.location.pathname.startsWith("/maintenance") &&
      !hasTypedProductError(data)
    ) {
      navigateToMaintenance({
        retryAfter: response.headers.get("Retry-After"),
        componentStatus: response.headers.get("X-Maintenance-Status"),
      })
    }
  }
  if (!response.ok) {
    throw new HttpError(
      `Request to ${url} failed with ${response.status}`,
      response.status,
      url,
      data
    )
  }
  return { data, response, status: response.status }
}

async function send<T>(path: string, init: HttpRequestInit): Promise<T> {
  const { data } = await performRequest<T>(path, init)
  return data
}

export const http = {
  request: performRequest,
  get: <T = unknown>(
    path: string,
    init: Omit<HttpRequestInit, "method" | "body"> = {}
  ): Promise<T> => send<T>(path, { ...init, method: "GET" }),
  post: <T = unknown>(
    path: string,
    body?: unknown,
    init: Omit<HttpRequestInit, "method"> = {}
  ): Promise<T> => send<T>(path, { ...init, method: "POST", body }),
  put: <T = unknown>(
    path: string,
    body?: unknown,
    init: Omit<HttpRequestInit, "method"> = {}
  ): Promise<T> => send<T>(path, { ...init, method: "PUT", body }),
  patch: <T = unknown>(
    path: string,
    body?: unknown,
    init: Omit<HttpRequestInit, "method"> = {}
  ): Promise<T> => send<T>(path, { ...init, method: "PATCH", body }),
  del: <T = unknown>(
    path: string,
    init: Omit<HttpRequestInit, "method" | "body"> = {}
  ): Promise<T> => send<T>(path, { ...init, method: "DELETE" }),
}

// Test-only: reset module state between cases.
export function __resetHttpForTests(): void {
  refreshInFlight = null
  backofficeRefreshInFlight = null
  impersonationEndInFlight = null
  signOutsInFlight.tenant = 0
  signOutsInFlight.backoffice = 0
}
