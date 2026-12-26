# Refresh Token System

## Overview

Inventario uses a **dual-token authentication model**: a short-lived JWT access token
combined with a long-lived refresh token. This design limits the damage window of a
stolen access token while keeping users logged in across browser sessions without
requiring them to re-enter credentials every 15 minutes.

## Token Types

| Property | Access Token | Refresh Token |
|---|---|---|
| Lifetime | 15 minutes | 30 days |
| Format | Signed JWT (HS256) | Random 256-bit value |
| Transport | `Authorization: Bearer` header | httpOnly Secure cookie |
| Storage (client) | `localStorage` | Browser cookie (not accessible via JS) |
| Storage (server) | Stateless (validated by signature) | SHA-256 hash in DB |
| Revocable | Yes (via blacklist) | Yes (DB `revoked_at` field) |
| Scope | Any API endpoint | Cookie path `/api/v1` (covers `/api/v1/auth/*` + `/api/v1/admin/impersonation/end`) |

The refresh token cookie is set with `HttpOnly`, `Secure`, and `SameSite=Strict` flags,
which means JavaScript cannot read it and it will not be sent to third-party origins.

## Authentication Flows

### Login

```mermaid
sequenceDiagram
    participant C as Client (Browser)
    participant A as Auth API
    participant DB as Database

    C->>A: POST /api/v1/auth/login {email, password}
    A->>DB: Look up user by email
    DB-->>A: User record
    A->>A: Verify password hash
    A->>A: Generate JWT access token (15 min, with JTI)
    A->>A: Generate random refresh token (32 bytes)
    A->>DB: Store SHA-256 hash of refresh token
    DB-->>A: Stored
    A-->>C: 200 {access_token, token_type, expires_in, user}
    Note over A,C: Set-Cookie: refresh_token=<raw> HttpOnly Secure SameSite=Strict
```

On success, the client receives:
- The **access token** in the JSON body — stored in `localStorage` and attached to
  subsequent API requests via `Authorization: Bearer`.
- The **refresh token** as a cookie — the browser stores it automatically; it is
  invisible to JavaScript.

The raw refresh token value is **never stored on the server**. Only its SHA-256 hash
is persisted in the `refresh_tokens` table, so a database breach does not expose
usable tokens.

---

### Normal API Request

Once authenticated, every API request includes the access token:

```
Client  ──── GET /api/v1/... Bearer <access_token> ────►  API
        ◄─── 200 + data ─────────────────────────────────
```

The JWT middleware:
1. Extracts the token from `Authorization: Bearer` (or `?token=` query param for file access).
2. Verifies the HMAC-SHA256 signature and expiration.
3. If a blacklist service is wired, checks that the token's `jti` claim has not been
   revoked and that the user has not been force-logged-out. The force-logout stamp and the
   token's `iat` are whole seconds, so a token issued in the stamp's second counts as issued
   before it and is refused. A sign-in or refresh that would start a session in that second
   first waits for the next one (at most a second, `waitPastUserStamp`), before it stores
   the refresh token and mints the access token, so the new session is accepted when the
   servers' clocks agree. Starting an impersonation waits the same way for the target's
   stamp. Every writer of the stamp writes its change and revokes the refresh tokens
   first, so a sign-in under way during the change is refused by the checks it makes after
   its store.
4. Loads the user record from the database and injects it into the request context.

---

### Silent Token Refresh (Frontend)

When an access token expires, the frontend automatically obtains a new one without
user interaction:

```mermaid
sequenceDiagram
    participant C as Client (Browser)
    participant I as http.ts wrapper
    participant A as Auth API
    participant DB as Database

    C->>I: API request fails with 401
    I->>I: Is this an auth endpoint? → skip
    I->>I: Is a refresh already in progress? → queue request
    I->>A: POST /api/v1/auth/refresh (sends refresh_token cookie automatically)
    A->>A: Hash the cookie value
    A->>DB: Look up token by hash (revoked rows ARE returned, not filtered)
    DB-->>A: RefreshToken record
    A->>A: IsExchanged()? → reuse detected (#967 H4): revoke ALL the user's tokens + audit-warn → 401
    A->>A: Else IsValid()? (revoked_at nil, not expired) No → plain 401, nothing else ends
    A->>DB: Look up user
    DB-->>A: User record
    A->>DB: Rotate (#967 H2): INSERT a fresh 30-day row, then revoke the consumed row
    A->>A: Issue new JWT access token (15 min), rti = NEW row id
    A-->>I: 200 {access_token, ...} + Set-Cookie: rotated refresh_token
    I->>I: Store new access_token in localStorage
    I->>I: Notify all queued requests with new token
    I->>C: Retry original request with new token
```

Key properties of the refresh logic (`frontend/src/lib/http.ts`, fetch-based — no axios):
- **Deduplication**: if multiple requests fail with 401 simultaneously, only one refresh
  call is made; other requests are queued and retried once the new token arrives.
- **Loop prevention**: auth endpoint requests (`/auth/*`) are never retried to avoid
  infinite loops on credential failures.
- **Graceful degradation**: if the refresh call itself fails (cookie missing, token
  expired, revoked), the interceptor clears local auth state and redirects to `/login`.

### Server-side hardening (#967)

`POST /api/v1/auth/refresh` rotates and self-defends; the tenant plane now mirrors the
back-office plane (#1785):

- **Rotation (H2).** Every successful refresh persists a fresh 30-day refresh-token row
  (BEFORE revoking the consumed one, so a transient DB error leaves the existing session
  usable) and sets a new `refresh_token` cookie. It then revokes the consumed row with
  `ConsumeByID` (`Consume` in the back office), one `UPDATE ... WHERE revoked_at IS NULL`
  that reports whether this call revoked it, and hands out the new session only when it
  did. Of two refreshes of one cookie sent at the same moment one rotates; the other
  revokes the row it stored and answers `401` without touching the cookie. That refusal is
  not reuse detection: the two refreshes are most often one browser, the response of the
  first sets the cookie that replaces the consumed one, and the cascade would end every
  session of the account. A later replay of the consumed cookie meets reuse detection,
  since its row is marked as exchanged by then. The minted access token carries the
  **new** row id as its `rti` claim so `/users/me/sessions` keeps resolving the caller's
  current session. A stolen cookie is therefore valid only until the legitimate client's
  next refresh (≈ the access-token lifetime, 15 min).
  - Sessions-list effect: because each refresh **replaces** the row, a refresh-only session
    shows `last_used_at` as null on `GET /users/me/sessions` (the FE falls back to
    `created_at`, which advances each rotation), and the active row's id / IP / user-agent
    now reflect the **latest** refresh rather than the original login. `is_current` is
    unaffected — it is resolved from the access token's `rti` claim, not the cookie hash.
- **Reuse detection (H4).** `GetByTokenHash` returns revoked rows unfiltered, so a cookie
  that hashes to an exchanged row means the legitimate session has rotated past it —
  i.e. a replay. The handler revokes **all** of that user's refresh tokens
  (`RevokeByUserID`), stamps the user in the token blacklist (`BlacklistUserTokens`, the
  `backoffice:<id>` key for an operator) so the access tokens of those sessions are refused
  too, emits a `slog.Warn("Refresh token reuse detected", …)` plus a durable
  audit row (`Action="refresh_token_reuse_detected"`), and returns a `401` byte-identical to
  the plain refusal (opaque to the attacker). A token that *expired*, or whose session was
  *ended*, is **not** treated as theft: it gets the plain `401` with a cleared cookie, and
  no other session ends. The log line names the user, the truncated IP and the reason. An
  ended session also leaves a failed `refresh` audit row (`backoffice.refresh` for an
  operator) with the message `session ended`; an expired token leaves none.
  - Why a row is revoked is in `session_ended`. Every end of a session (`RevokeByID`,
    `RevokeByUserID`, `RevokeAllExceptID`; `Revoke` and `RevokeByBackofficeUserID` in the
    back office) sets it together with `revoked_at`: a sign-out here or from another device,
    a new password, a block, an administrator, reuse detection itself. The exchange
    (`ConsumeByID`, `Consume`) leaves it `false`. `IsExchanged()` is "revoked and not
    `session_ended`".
  - The first write to a row decides, since the others touch only a row that is not
    revoked yet. A sign-out that meets a running rotation leaves the consumed row
    exchanged, and a rotation that meets a sign-out hands out no session.
  - `RevokeByUserID` and `RevokeByBackofficeUserID` are the exception. They end every
    session of the user, so they also set `session_ended` on the rows that were exchanged
    before and keep their `revoked_at`. The newer token of an exchanged one cannot outlive
    this: a rotation stores it before it consumes the old token, so the revocation either
    finds it or makes the consume fail, and the rotation is refused. `RevokeAllExceptID`
    leaves exchanged rows alone, because the row it keeps can be the newer token of one.
  - `false` is the default, so a row revoked by a server that does not know the column
    counts as exchanged. During a rolling upgrade a device that was signed out can therefore
    still end every session when it comes back, if an old pod handled the sign-out or handles
    the refresh; no exchange is ever taken for a sign-out.
  - Trade-off: a benign stale tab replaying after a rotation also trips the cascade
    (one extra "reuse detected" log + an idempotent revoke-all, and the stamp signs the
    account out at once). The FE single-flights refresh per tab, so this only happens across
    tabs racing the same expiry, when one tab's refresh reads the token after the other's
    has revoked it; two refreshes that both read it first get the plain refusal described
    under Rotation. It is the intended, safe H4 semantics, not a real incident.
- **Changes during a sign-in or a rotation.** A password change or reset, a block or
  deactivation, and a tenant suspension store their change first and revoke the refresh
  tokens after. A sign-in or refresh that stores its token between the two would keep a
  session the revocation never saw, so both check again after the store.
  - A sign-in reads the account back with its `last_login_at` write and refuses the session
    when the account is inactive, its tenant is not active, or its password hash is not the
    one the sign-in checked. The hash check applies to a password sign-in and to the
    two-factor step that follows one; the challenge token carries an HMAC of the checked
    hash, so a password change between the two steps ends the challenge as well. Once a
    second step verified its code, it adds the challenge's `jti` to the token blacklist only
    if it is not there yet (`BlacklistTokenIfAbsent`, `SET NX` in Redis), and signs in only
    when its own call added it. A later second step with that challenge is refused when it
    reads the challenge, and of two second steps sent at the same moment, each with its own
    valid code, one signs in and the other is refused; a backup code the refused step
    verified stays used. When the blacklist cannot be reached
    the step signs in, as the access-token check lets a token through; the code it consumed
    is single-use on its own. Magic-link and OAuth sign-ins are not refused on a password
    change, which takes away neither the mailbox nor the provider account.
  - A refresh reads the account the same way, comparing the hash with the one it read when
    it started, and then revokes the consumed refresh token: when that row was revoked or
    deleted meanwhile, the rotated token is revoked and the refresh answers `401`. This also
    covers the events that change nothing but the tokens: an administrator or the user
    ending sessions, turning off two-factor authentication, reuse detection.
  - The back office applies the same checks to operators: the password sign-in, its
    two-factor step and `POST /api/v1/backoffice/auth/refresh` read the operator account
    again after storing the token, and refuse the session when the account is inactive or
    its password hash changed; the refresh also refuses it when the consumed token was
    revoked meanwhile, by an end of the sessions or by another refresh. A refusal revokes
    the new token, answers as the path answers a disabled account or a wrong credential,
    and writes the reason to the audit log.
  - A revocation of a user's refresh tokens (`RevokeByUserID`, `RevokeAllExceptID`, and
    `RevokeByBackofficeUserID` for an operator) and the store of a token for that user do
    not overlap: on PostgreSQL both take a transaction-scoped advisory lock on the user and
    the token table, shared to store and exclusive to revoke. The revocation either finds
    the rotated token, or commits before the store ends, and the consumed token is revoked
    already when the refresh revokes it after the store. Both transactions set
    `READ COMMITTED` before they take the lock, whatever `default_transaction_isolation`
    says, so the revocation's `UPDATE` sees the tokens stored while it waited. The
    refresh's revocation of the consumed token sets `READ COMMITTED` too: when it waits on
    the row lock of a revocation, it reads the row again once that one commits.
- **Rate limit (H1).** `/refresh` has its own generous per-IP budget
  (`CheckRefreshAttempt`, 60 / 15 min) — deliberately NOT the tight login budget, since
  periodic multi-tab refresh is normal traffic and refresh tokens (256-bit) are
  unbrute-forceable. Exceeding it returns `429` with `Retry-After`. `/logout` is unlimited.

> **Impersonation sessions are not refreshable.** When an admin starts an impersonation
> session (`POST /api/v1/admin/users/{userID}/impersonate`), the server replaces the admin's
> `refresh_token` cookie with a non-refreshable impersonation marker value (prefix
> `imp:`). `POST /auth/refresh` rejects the request with a `401` whenever the bearer
> token carries the `imp` claim **or** the refresh cookie holds that marker — so the
> cookie-based refresh path (the one the FE interceptor actually uses, with no
> `Authorization` header) cannot silently mint a fresh *admin* access token mid-session.
> The short-lived impersonation access token (≤ 30 min) therefore expires hard: the
> operator ends the session via `POST /api/v1/admin/impersonation/end`, which restores the
> admin's original refresh cookie from the server-side return slot.
>
> `POST /api/v1/admin/impersonation/end` is mounted **without** the JWT middleware and
> self-validates the impersonation token off the `Authorization` header: it always
> verifies the signature and requires the `imp=true` claim, but tolerates an expired
> `exp`. This lets an operator who let the impersonation token lapse while idle still
> end the session (and be restored) instead of being forced into a full re-login. The
> relaxation is `exp`-only — a forged token fails signature verification and an expired
> *non-impersonation* token fails the `imp` check, so neither is admitted; the
> `jti`-keyed return slot plus the `slot.AdminUserID == impersonated_by` assertion
> remain the real authorization.

---

### Logout

```mermaid
sequenceDiagram
    participant C as Client (Browser)
    participant A as Auth API
    participant BL as Token Blacklist
    participant DB as Database

    C->>A: POST /api/v1/auth/logout (Authorization: Bearer <access_token>)
    Note over A,C: refresh_token cookie sent automatically
    A->>BL: BlacklistToken(jti, exp) — access token cannot be reused
    A->>DB: Hash cookie → GetByTokenHash → RevokeByID: set revoked_at and session_ended
    A-->>C: 200 {message: "Logged out successfully"}
    Note over A,C: Set-Cookie: refresh_token= MaxAge=-1 (delete cookie)
```

After logout:
- The **access token** is added to the blacklist keyed by its `jti` claim for the
  remainder of its TTL. Any in-flight request using the old token will be rejected.
- The **refresh token** record in the database has its `revoked_at` timestamp and
  `session_ended` set. A refresh with that cookie gets a `401` and ends no other session.
- A logout with a token that was exchanged before answers as usual, logs a warning and
  writes a failed audit row under an action of its own, `logout_exchanged_token`
  (`backoffice.logout_exchanged_token` for an operator).
- The browser cookie is deleted by sending a `Set-Cookie` with `MaxAge=-1`.

> **Logout during an impersonation session.** While impersonating, the `refresh_token`
> cookie holds the `imp:<jti>` marker, not a real token — hashing it would find no
> database row. So logout detects the marker, resolves the server-side return slot by
> its `jti`, and revokes the **operator's genuine refresh token** held in that slot
> (then drops the slot). This guarantees an operator who logs out mid-impersonation
> actually terminates their real admin credential rather than leaving it `valid` in the
> database for its full lifetime. A normal (non-marker) cookie takes the plain
> hash-then-revoke path unchanged.

---

## Backend Design

### Component Overview

```
┌──────────────────────────────────────────────────┐
│                  HTTP Request                    │
└──────────────────┬───────────────────────────────┘
                   │
        ┌──────────▼──────────┐
        │   JWTMiddleware     │  ← validates token signature,
        │  (RequireAuth)      │    expiry, blacklist, user
        └──────────┬──────────┘
                   │ (user injected into context)
        ┌──────────▼──────────┐
        │    Route Handler    │
        └─────────────────────┘

Auth-specific routes (/api/v1/auth/*):
  POST /login    → issues access token + refresh cookie
  POST /refresh  → exchanges refresh cookie for new access token
  POST /logout   → revokes both tokens
  GET  /me       → returns current user (requires auth)
```

### Access Token (JWT)

The JWT payload contains:

```
{
  "jti":             "<uuid>",  // unique token ID for blacklisting
  "user_id":         "<uuid>",  // user identifier
  "is_system_admin": false,     // advisory FE hint (#1784); never the authz gate
  "token_type":      "access",  // distinguishes access from mfa_token, etc.
  "iat":             <unix timestamp>,
  "exp":             <unix timestamp>, // iat + 15 minutes
  "rti":             "<uuid>"   // optional: refresh-token row id (for /users/me/sessions)
}
```

See `issueAccessToken` in `go/apiserver/auth.go`. There is **no** `role` claim;
authorization is enforced server-side (`is_system_admin` is re-checked against
`system_admin_grants`, and per-group roles come from the membership tables).

The token is signed with HMAC-SHA256 using the server's `--jwt-secret`.

### Refresh Token (Database Record)

```
refresh_tokens table
├── id           (UUID)
├── tenant_id    (UUID, FK → tenants)
├── user_id      (UUID, FK → users)
├── token_hash   (VARCHAR 128) — SHA-256 of the raw token, URL-safe base64
├── expires_at   (TIMESTAMP)   — 30 days from creation
├── created_at   (TIMESTAMP)
├── last_used_at (TIMESTAMP)   — set on login; refresh now ROTATES (revokes this row,
│                                 inserts a fresh one) rather than bumping this in place (#967)
├── ip_address   (VARCHAR 45)  — client IP at creation
├── user_agent   (TEXT)        — browser UA at creation
├── revoked_at   (TIMESTAMP)   — set when the session ends or the token is exchanged; NULL = active
└── session_ended (BOOLEAN)    — true: revoked because the session ended, or exchanged and all
                                  sessions of the user ended since; false on a revoked row:
                                  exchanged for a newer token
```

Row-Level Security policies ensure that application-role queries are automatically
filtered by `tenant_id` + `user_id`, preventing cross-user data access even if
application logic has a bug.

### Token Blacklist

The blacklist supports two granularities:

| Operation | Purpose |
|---|---|
| `BlacklistToken(jti, exp)` | Revoke a single access token (used on logout) |
| `BlacklistUserTokens(userID, duration)` | Force-logout all sessions (e.g., password change) |

Three implementations are provided:

- **Redis** (recommended for production / multi-instance) — uses `SET key <value> EX <ttl>`,
  where a user entry holds the Unix second of the stamp; entries auto-expire, no manual
  cleanup needed. Configure via `--token-blacklist-redis-url`
  (or `INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL` env var).
- **In-memory** (single-instance, default) — uses a guarded map with a background
  cleanup goroutine. State is lost on process restart. A warning is logged at startup
  when this fallback is active.
- **No-op** (development only) — never blocks any token. Useful when 15-minute TTLs
  are an acceptable trade-off and revocation is not needed.

> **Impersonation tokens and blacklist durability.** Ending an admin impersonation
> session (`POST /api/v1/admin/impersonation/end`) revokes the impersonation access token by
> adding its `jti` to the blacklist. This revocation is durable only with a
> Redis-backed blacklist. With the in-memory blacklist (the single-instance default),
> a process restart loses the entry, so an already-ended impersonation token is
> accepted again by the JWT middleware until its TTL expires — bounded by the
> impersonation TTL ceiling of 30 minutes (`INVENTARIO_RUN_IMPERSONATION_TTL`).
> Deployments that rely on instant, restart-proof impersonation revocation should
> configure `INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL`.

---

## Frontend Design

### Token Storage

| Data | Storage | Reason |
|---|---|---|
| Access token | `localStorage` | Must be readable by JS to attach to `Authorization` header |
| Refresh token | httpOnly cookie | Managed by browser; not accessible to JS — XSS-proof |
| User profile | `localStorage` | Cached for immediate display without an extra API call |

### Request Pipeline

```
┌─────────────────┐   attach Bearer token   ┌──────────────────┐
│  React component │ ──── API request ──────►│  http.ts wrapper  │
│  / TanStack hook │                         │  (request stage)  │
└─────────────────┘                         └─────────┬────────┘
                                                   │
                                          ┌────────▼────────┐
                                          │  Backend API     │
                                          └────────┬────────┘
                                                   │
                                          ┌────────▼────────────────────┐
                                          │  http.ts (response stage)    │
                                          │                              │
                                          │  200 → pass through          │
                                          │                              │
                                          │  401 (non-auth endpoint):    │
                                          │   1. Call POST /auth/refresh │
                                          │   2. Store new access_token  │
                                          │   3. Retry original request  │
                                          │                              │
                                          │  401 (refresh failed):       │
                                          │   clear localStorage         │
                                          │   redirect to /login         │
                                          └──────────────────────────────┘
```

### Concurrent Request Handling

If multiple requests fail with 401 at the same time (e.g., several components load
simultaneously with an expired token), a flag prevents multiple concurrent refresh
calls. Requests that arrive while a refresh is in progress are queued and retried with
the new token as soon as it arrives.

```
Request A  ─── 401 ──► start refresh ──────────────── retry with new token ──►
Request B  ─── 401 ──► queue ─────────────────────── retry with new token ──►
Request C  ─── 401 ──► queue ─────────────────────── retry with new token ──►
                              │ POST /auth/refresh │
```

---

## Security Considerations

### Why httpOnly Cookies for the Refresh Token?

XSS attacks can steal values from `localStorage`, but cannot read httpOnly cookies.
Keeping the long-lived refresh token in a cookie means a successful XSS attack can
only use the access token until it expires (≤ 15 minutes), and cannot silently
extend the session.

### Why Hash the Refresh Token in the Database?

A database breach would otherwise expose raw refresh tokens, giving attackers
permanent session access. Storing only the SHA-256 hash means the attacker gets
unusable hashes; the raw token only ever exists in transit and in the browser cookie.

### Cookie Flags

- `HttpOnly` — not readable by JavaScript
- `Secure` — only sent over HTTPS
- `SameSite=Strict` — not sent on cross-site requests; prevents CSRF
- `Path=/api/v1` — the common ancestor of the auth endpoints (`/api/v1/auth/*`)
  and `POST /api/v1/admin/impersonation/end`, so the impersonation end-of-session
  flow can read the cookie. A legacy cookie at `/api/v1/auth` is actively cleared
  (`clearLegacyRefreshCookie`). See `refreshTokenCookiePath` in `go/apiserver/auth.go`.

### JTI and Immediate Revocation

Because access tokens are stateless JWTs, they remain valid until expiry even after
logout — unless the server maintains a blacklist. The `jti` (JWT ID) claim is a unique
identifier per token that allows instant revocation by adding it to the blacklist on
logout.

### Multi-Instance Deployments

The in-memory blacklist does not share state between server instances. For deployments
with more than one backend process, set `--token-blacklist-redis-url` so that a token
blacklisted by instance A is also rejected by instance B. The server logs a warning
at startup when the in-memory fallback is active.

---

## Configuration Summary

| Setting | Description |
|---|---|
| `--jwt-secret` | Required. HMAC signing key for access tokens. |
| `--token-blacklist-redis-url` | Optional. Redis URL (e.g. `redis://localhost:6379/0`). If omitted, in-memory blacklist is used with a startup warning. Also settable via `INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL`. |
| Access token TTL | 15 minutes (hard-coded; adjust `accessTokenExpiration` in `auth.go`). |
| Refresh token TTL | 30 days (hard-coded; adjust `refreshTokenExpiration` in `auth.go`). |
