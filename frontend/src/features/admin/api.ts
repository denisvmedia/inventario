// Pure data-layer for the platform admin surface (#1752 foundation).
// Thin wrappers over the generated OpenAPI types for the /api/v1/admin/*
// endpoints — the admin BE foundation (#1745) merged the routes. Hooks
// live in `./hooks.ts`. Mirrors `features/locations/api.ts`.
//
// The /admin/* endpoints are platform-wide: they are NOT under /g/{slug}/,
// so the http client's group rewrite leaves them untouched (no /admin
// prefix in GROUP_SCOPED_PREFIXES).
import { http, HttpError } from "@/lib/http"
import {
  clearAuth,
  getImpersonationReturn,
  setAccessToken,
  setCsrfToken,
  setImpersonationReturn,
} from "@/lib/auth-storage"
import { setBackofficeAccessToken } from "@/features/backoffice/auth/storage"
import type { Schema } from "@/types"
import {
  failedJobsQuery,
  resolveFailedJobs,
  type FailedJobListMeta,
} from "@/features/failed-jobs/api"
import type {
  AdminFailedJobsBulkParams,
  AdminFailedJobsParams,
  AdminGroupsParams,
  AdminTenantsParams,
  AdminTenantUsersParams,
} from "./keys"

// A tenant row as returned by GET /admin/tenants — carries computed
// user_count / group_count alongside the tenant identity. The detail
// endpoint (GET /admin/tenants/{id}) returns the very same shape.
export type AdminTenant = Schema<"jsonapi.AdminTenantListItem">

// A tenant's lifecycle status: active | suspended | inactive.
export type TenantStatus = NonNullable<AdminTenant["status"]>

// Body for POST /admin/tenants. Only `name` is required: the BE generates
// the slug from it when `slug` is empty and defaults `status` to active.
export type AdminTenantCreateRequest = Schema<"apiserver.AdminTenantCreateRequest">

// Body for PATCH /admin/tenants/{id}. Every field is optional and only the
// ones sent change; an empty `domain` removes the custom domain.
export type AdminTenantUpdateRequest = Schema<"apiserver.AdminTenantUpdateRequest">

// Body for POST /admin/tenants/{id}/suspend and /reactivate. `reason` is
// required, 1 to 500 characters.
export type AdminTenantStatusRequest = Schema<"apiserver.AdminTenantStatusRequest">

// A user row as returned by GET /admin/tenants/{id}/users — carries the
// computed group_membership_count alongside identity + activity.
export type AdminTenantUser = Schema<"jsonapi.AdminUserListItem">

// A group row as returned by GET /admin/groups — carries computed
// member_count and an owning-tenant chip.
export type AdminGroup = Schema<"jsonapi.AdminGroupListItem">

// A single group as returned by GET /admin/groups/{id} (and by the
// soft-delete DELETE, which echoes the post-transition row). Carries the
// same computed member_count / tenant chip as a list row plus created_by.
export type AdminGroupDetail = Schema<"jsonapi.AdminGroupDetail">

// The full per-user admin detail as returned by GET /admin/users/{id} —
// identity, is_active, last_login_at, group memberships, and the
// `active_session_count` (the BE returns a count, not a session list).
export type AdminUserDetail = Schema<"jsonapi.AdminUserDetail">

// A single group-membership row inside AdminUserDetail.
export type AdminUserGroupMembership = Schema<"jsonapi.AdminUserGroupMembership">

// A group role: viewer | user | admin | owner. Used by the membership
// editor's inline role <Select> and the add-member dialog.
export type GroupRole = Schema<"models.GroupRole">

// A member row as returned by GET /admin/groups/{id}/members — the
// membership identity (group_id, member_user_id, role, joined_at) plus a
// nested `user` chip (id, name, email). Every field is optional in the
// generated types (codegen quirk); the editor guards accordingly.
export type AdminGroupMember = Schema<"jsonapi.AdminGroupMember">

// Body for POST /admin/groups/{id}/members — the BE takes a resolved
// `userID` (NOT an email); the editor resolves email → userID client-side
// via listAdminTenantUsers before calling this.
export type AdminAddMemberRequest = Schema<"apiserver.AdminAddMemberRequest">

// Body for POST /admin/users/{id}/block — `reason` is required (max 500
// chars); `force` overrides the "cannot block another system admin" guard.
export type AdminBlockRequest = Schema<"apiserver.AdminBlockRequest">

// Body for POST /admin/users/{id}/unblock — `reason` is required (max 500).
export type AdminUnblockRequest = Schema<"apiserver.AdminUnblockRequest">

// The post-mutation user snapshot returned by block / unblock — a narrower
// identity view (id, email, name, is_active, is_system_admin, tenant_id).
export type AdminUserView = Schema<"apiserver.AdminUserView">

// Pagination envelope shared by the admin list endpoints.
export type AdminListMeta = Schema<"jsonapi.AdminListMeta">

// The active-impersonation snapshot powering the persistent banner.
export type ImpersonationState = Schema<"apiserver.ImpersonationStateResponse">
export type ImpersonationUser = Schema<"apiserver.ImpersonationUserView">
// The OPERATOR shape (Phase 5 #1785). The operator is a back-office user,
// not a tenant user, so its wire shape (id, email, name, role) differs
// from ImpersonationUserView (which carries tenant_id, no role).
export type ImpersonationOperator = Schema<"apiserver.ImpersonationOperatorView">

// The login envelope returned by POST /admin/users/{id}/impersonate (user =
// the TARGET). Same shape as the tenant /auth/login response —
// { access_token, csrf_token, user, … } — because the impersonation
// session lives on the TENANT plane (the operator becomes the target
// tenant user). End-impersonation uses a different shape, see
// `BackofficeImpersonationEndResponse` below.
export type LoginResponse = Schema<"apiserver.LoginResponse">

// The back-office login envelope returned by POST /admin/impersonation/end
// (#1785 Phase 5). The end-flow restores the operator's BACK-OFFICE
// session (not a tenant session): the BE moved start/end onto the
// back-office plane so the operator's identity is what gets re-established
// — `user` is a BackofficeProfile, `access_token` is `aud=backoffice`,
// and the response sets a fresh back-office refresh cookie at
// /api/v1/backoffice. The FE writes through the back-office storage keys
// rather than the tenant ones.
export type BackofficeImpersonationEndResponse = Schema<"apiserver.BackofficeLoginResponse">

type AdminTenantsResponse = Schema<"jsonapi.AdminTenantsResponse">
type AdminTenantResponse = Schema<"jsonapi.AdminTenantResponse">
type AdminUsersResponse = Schema<"jsonapi.AdminUsersResponse">
type AdminGroupsResponse = Schema<"jsonapi.AdminGroupsResponse">
type AdminGroupResponse = Schema<"jsonapi.AdminGroupResponse">
type AdminUserResponse = Schema<"jsonapi.AdminUserResponse">
type AdminUserEnvelope = Schema<"apiserver.AdminUserEnvelope">
type AdminGroupMembersResponse = Schema<"jsonapi.AdminGroupMembersResponse">
// The add / role-change endpoints echo a *different* shape from the list:
// a single-resource envelope (`data.attributes`) carrying the membership
// view (group_id, member_user_id, role, tenant_id, joined_at) — NOT the
// list's `AdminGroupMember`. The editor refetches the list afterwards, so
// only the envelope's existence is asserted, not its contents.
type AdminMemberEnvelope = Schema<"apiserver.AdminMemberEnvelope">

export interface AdminTenantsResult {
  tenants: AdminTenant[]
  meta: AdminListMeta
}

export interface AdminTenantUsersResult {
  users: AdminTenantUser[]
  meta: AdminListMeta
}

export interface AdminGroupsResult {
  groups: AdminGroup[]
  meta: AdminListMeta
}

// Lists tenants across the whole platform. Pagination + free-text search
// (?q matches name/slug/domain) + sort are all server-side; the caller
// passes them through `params`.
export async function listAdminTenants(
  params: AdminTenantsParams = {},
  signal?: AbortSignal
): Promise<AdminTenantsResult> {
  const query = new URLSearchParams()
  if (params.page !== undefined) query.set("page", String(params.page))
  if (params.perPage !== undefined) query.set("per_page", String(params.perPage))
  if (params.q) query.set("q", params.q)
  if (params.sort) query.set("sort", params.sort)
  if (params.order) query.set("order", params.order)
  const qs = query.toString()
  const path = qs ? `/admin/tenants?${qs}` : "/admin/tenants"
  const body = await http.get<AdminTenantsResponse>(path, { signal })
  return {
    tenants: body.data ?? [],
    meta: body.meta ?? {},
  }
}

// Reads a single tenant by ID. The BE returns the same AdminTenantListItem
// shape as a list row (computed user_count / group_count, no nested
// users/groups) — those listings live behind their own endpoints.
export async function getAdminTenant(tenantId: string, signal?: AbortSignal): Promise<AdminTenant> {
  const body = await http.get<AdminTenantResponse>(
    `/admin/tenants/${encodeURIComponent(tenantId)}`,
    { signal }
  )
  // The BE returns HTTP 404 for a missing tenant; a 200 with no `data`
  // (or a `data` object lacking an `id`) would be a malformed response.
  // Fail fast instead of masking it — an empty `{}` would otherwise
  // silently render as not-found, hiding a backend bug behind a 404-like
  // UI.
  if (!body.data || !body.data.id) {
    throw new Error(`Admin tenant response for "${tenantId}" is missing its payload`)
  }
  return body.data
}

// Every tenant write answers with the tenant's detail row, the shape
// getAdminTenant returns. A 2xx without one is a malformed response.
function tenantFromWrite(body: AdminTenantResponse, what: string): AdminTenant {
  if (!body.data || !body.data.id) {
    throw new Error(`Admin tenant ${what} response is missing its payload`)
  }
  return body.data
}

// Creates a tenant (POST /admin/tenants, 201). Codes the caller branches
// on: 409 `tenant.slug_taken` and `tenant.domain_taken`, 422
// `tenant.domain_reserved` for a domain under the tenant base domain; any
// other 422 carries field errors under data.attributes (name, slug, domain,
// status).
export async function createAdminTenant(payload: AdminTenantCreateRequest): Promise<AdminTenant> {
  const body = await http.post<AdminTenantResponse>("/admin/tenants", payload)
  return tenantFromWrite(body, "create")
}

// Updates a tenant's name, slug, domain or status (PATCH
// /admin/tenants/{id}). Same error codes as createAdminTenant, plus 422
// `admin.tenant.serves_this_host` for a change that takes the tenant serving
// the back office off its host (a status away from active, or the slug or
// domain the host was resolved by).
export async function updateAdminTenant(
  tenantId: string,
  payload: AdminTenantUpdateRequest
): Promise<AdminTenant> {
  const body = await http.patch<AdminTenantResponse>(
    `/admin/tenants/${encodeURIComponent(tenantId)}`,
    payload
  )
  return tenantFromWrite(body, "update")
}

// Suspends a tenant (POST /admin/tenants/{id}/suspend): its users cannot
// sign in and their sessions end. Typed 422 codes:
// `admin.tenant.reason_required`, `admin.tenant.reason_too_long`,
// `admin.tenant.serves_this_host`.
export async function suspendAdminTenant(
  tenantId: string,
  payload: AdminTenantStatusRequest
): Promise<AdminTenant> {
  const body = await http.post<AdminTenantResponse>(
    `/admin/tenants/${encodeURIComponent(tenantId)}/suspend`,
    payload
  )
  return tenantFromWrite(body, "suspend")
}

// Reactivates a suspended or inactive tenant (POST
// /admin/tenants/{id}/reactivate). Shares the reason codes with suspend.
export async function reactivateAdminTenant(
  tenantId: string,
  payload: AdminTenantStatusRequest
): Promise<AdminTenant> {
  const body = await http.post<AdminTenantResponse>(
    `/admin/tenants/${encodeURIComponent(tenantId)}/reactivate`,
    payload
  )
  return tenantFromWrite(body, "reactivate")
}

// Starts deleting a tenant and everything in it (DELETE
// /admin/tenants/{id}). The BE suspends the tenant, answers 202 with the
// suspended row, and deletes it in the background; a failed deletion leaves
// it suspended and the same request continues it. `confirmSlug` is the slug
// the operator typed; the BE compares it with the tenant's exactly, as
// `inventario tenants delete` does, and answers 422
// `admin.tenant.confirmation_mismatch` when it differs. 422
// `admin.tenant.serves_this_host` refuses the tenant behind the back
// office's own host.
export async function deleteAdminTenant(
  tenantId: string,
  confirmSlug: string
): Promise<AdminTenant> {
  const query = new URLSearchParams({ confirm_slug: confirmSlug })
  const body = await http.del<AdminTenantResponse>(
    `/admin/tenants/${encodeURIComponent(tenantId)}?${query.toString()}`
  )
  return tenantFromWrite(body, "delete")
}

// Lists the users belonging to one tenant. Pagination + free-text search
// (?q matches email/name) + the tri-state `?is_active` filter + sort are
// all server-side. `is_active` is only sent when explicitly true/false —
// omitting it entirely is the BE's "no filter" signal.
export async function listAdminTenantUsers(
  tenantId: string,
  params: AdminTenantUsersParams = {},
  signal?: AbortSignal
): Promise<AdminTenantUsersResult> {
  const query = new URLSearchParams()
  if (params.page !== undefined) query.set("page", String(params.page))
  if (params.perPage !== undefined) query.set("per_page", String(params.perPage))
  if (params.q) query.set("q", params.q)
  if (params.isActive !== undefined) query.set("is_active", String(params.isActive))
  if (params.sort) query.set("sort", params.sort)
  if (params.order) query.set("order", params.order)
  const qs = query.toString()
  const base = `/admin/tenants/${encodeURIComponent(tenantId)}/users`
  const body = await http.get<AdminUsersResponse>(qs ? `${base}?${qs}` : base, { signal })
  return {
    users: body.data ?? [],
    meta: body.meta ?? {},
  }
}

// Lists location groups across the platform. The tenant detail page pins
// `tenantID` so the Groups tab only shows that tenant's groups; `status`
// is the optional exact-match lifecycle filter.
export async function listAdminGroups(
  params: AdminGroupsParams = {},
  signal?: AbortSignal
): Promise<AdminGroupsResult> {
  const query = new URLSearchParams()
  if (params.tenantID) query.set("tenantID", params.tenantID)
  if (params.page !== undefined) query.set("page", String(params.page))
  if (params.perPage !== undefined) query.set("per_page", String(params.perPage))
  if (params.q) query.set("q", params.q)
  if (params.status) query.set("status", params.status)
  if (params.sort) query.set("sort", params.sort)
  if (params.order) query.set("order", params.order)
  const qs = query.toString()
  const path = qs ? `/admin/groups?${qs}` : "/admin/groups"
  const body = await http.get<AdminGroupsResponse>(path, { signal })
  return {
    groups: body.data ?? [],
    meta: body.meta ?? {},
  }
}

// Reads a single location group by ID. The BE returns the AdminGroupDetail
// shape — the same computed member_count / tenant chip as a list row, plus
// created_by.
export async function getAdminGroup(
  groupId: string,
  signal?: AbortSignal
): Promise<AdminGroupDetail> {
  const body = await http.get<AdminGroupResponse>(`/admin/groups/${encodeURIComponent(groupId)}`, {
    signal,
  })
  // The BE returns HTTP 404 for a missing group; a 200 with no `data`
  // (or a `data` object lacking an `id`) would be a malformed response.
  // Fail fast instead of masking it — an empty `{}` would otherwise
  // silently render as not-found, hiding a backend bug behind a 404-like
  // UI.
  if (!body.data || !body.data.id) {
    throw new Error(`Admin group response for "${groupId}" is missing its payload`)
  }
  return body.data
}

// Reads a single user's full admin detail by ID (GET /admin/users/{id}):
// identity, is_active, last_login_at, group memberships, and the
// active-session count. The BE returns HTTP 404 for a missing user; a 200
// with no `data` (or a `data` object lacking an `id`) is a malformed
// response — fail fast rather than masking it as a 404-like empty state
// (mirrors getAdminTenant).
export async function getAdminUser(userId: string, signal?: AbortSignal): Promise<AdminUserDetail> {
  const body = await http.get<AdminUserResponse>(`/admin/users/${encodeURIComponent(userId)}`, {
    signal,
  })
  if (!body.data || !body.data.id) {
    throw new Error(`Admin user response for "${userId}" is missing its payload`)
  }
  return body.data
}

// Soft-deletes a location group. The BE flips the group to
// `pending_deletion` and returns HTTP 200 with the post-transition
// AdminGroupDetail row — the same shape getAdminGroup returns. The call is
// idempotent: re-deleting an already-`pending_deletion` group also returns
// 200 with the unchanged row, so the caller never has to special-case it.
export async function softDeleteAdminGroup(
  groupId: string,
  signal?: AbortSignal
): Promise<AdminGroupDetail> {
  const body = await http.del<AdminGroupResponse>(`/admin/groups/${encodeURIComponent(groupId)}`, {
    signal,
  })
  // Same fail-fast guard as getAdminGroup: a 200 with no usable `data` is
  // a malformed response, not a successful delete.
  if (!body.data || !body.data.id) {
    throw new Error(`Admin group delete response for "${groupId}" is missing its payload`)
  }
  return body.data
}

// Blocks a user (POST /admin/users/{id}/block). `reason` is required and
// capped at 500 chars by the BE; `force` overrides the "cannot block
// another system admin" guard. Returns the post-transition user snapshot.
// Typed 422 codes the caller branches on: `admin.block.self_blocked`,
// `admin.block.admin_requires_force`, `admin.block.reason_required`,
// `admin.block.reason_too_long`.
export async function blockAdminUser(
  userId: string,
  payload: AdminBlockRequest
): Promise<AdminUserView> {
  const body = await http.post<AdminUserEnvelope>(
    `/admin/users/${encodeURIComponent(userId)}/block`,
    payload
  )
  // The BE returns the post-transition snapshot in `data.attributes`. A
  // 200 with a missing/incomplete envelope is a malformed response — fail
  // fast rather than yielding `{}`, which would otherwise be patched into
  // the user-detail cache as `is_active: undefined` (mirrors getAdminUser).
  const attributes = body.data?.attributes
  if (!attributes || !attributes.id || typeof attributes.is_active !== "boolean") {
    throw new Error(`Admin block response for "${userId}" is missing its payload`)
  }
  return attributes
}

// Unblocks a user (POST /admin/users/{id}/unblock). `reason` is required
// and capped at 500 chars; reason-validation 422 codes are shared with the
// block endpoint (`admin.block.reason_required` / `admin.block.reason_too_long`).
export async function unblockAdminUser(
  userId: string,
  payload: AdminUnblockRequest
): Promise<AdminUserView> {
  const body = await http.post<AdminUserEnvelope>(
    `/admin/users/${encodeURIComponent(userId)}/unblock`,
    payload
  )
  // Fail fast on a missing/incomplete envelope — see blockAdminUser.
  const attributes = body.data?.attributes
  if (!attributes || !attributes.id || typeof attributes.is_active !== "boolean") {
    throw new Error(`Admin unblock response for "${userId}" is missing its payload`)
  }
  return attributes
}

// Lists the members of one location group (GET /admin/groups/{id}/members).
// The BE returns the members in a flat `{ data: [...] }` envelope with no
// pagination or query params; an empty group is `{ "data": [] }` (a valid
// empty state, not an error) and an unknown group is HTTP 404 (surfaces as
// a thrown HttpError the caller branches on). A 200 with no `data` key at
// all is a malformed response — `?? []` would mask it as an empty group,
// so we treat a missing `data` array as a hard error (mirrors the
// fail-fast guards on the detail endpoints above).
export async function listAdminGroupMembers(
  groupId: string,
  signal?: AbortSignal
): Promise<AdminGroupMember[]> {
  const body = await http.get<AdminGroupMembersResponse>(
    `/admin/groups/${encodeURIComponent(groupId)}/members`,
    { signal }
  )
  if (!Array.isArray(body.data)) {
    throw new Error(`Admin group members response for "${groupId}" is missing its payload`)
  }
  return body.data
}

// Adds a user to a group (POST /admin/groups/{id}/members). The BE takes a
// resolved `userID` plus the granted `role`; the membership editor resolves
// the typed email to a userID via listAdminTenantUsers before calling this.
// On success the BE returns the `AdminMemberEnvelope` shape (a single
// `data.attributes` resource) — different from the list's row shape. The
// editor refetches the list on success, so this returns void: the envelope
// is consumed only as a fail-fast "did the write land" check.
//
// Typed 422 codes the caller branches on: `admin.member.tenant_mismatch`,
// `admin.member.invalid_role`, `admin.member.user_required`. An uncoded
// 422 (membership cap reached / already a member) and a 404 (unknown group
// or user) surface via the thrown HttpError's body.
export async function addAdminGroupMember(
  groupId: string,
  payload: AdminAddMemberRequest
): Promise<void> {
  const body = await http.post<AdminMemberEnvelope>(
    `/admin/groups/${encodeURIComponent(groupId)}/members`,
    payload
  )
  // A 201 with no usable envelope is a malformed response — fail fast
  // rather than reporting a phantom success (mirrors blockAdminUser).
  if (!body.data?.id) {
    throw new Error(`Admin add-member response for "${groupId}" is missing its payload`)
  }
}

// Removes a user from a group (DELETE /admin/groups/{id}/members/{userID}).
// The BE returns HTTP 204 with no body. Typed 422 codes the caller branches
// on: `group.last_owner` (removing the last owner) and `group.last_member`
// (removing the last member); a 404 means the user is not a member.
export async function removeAdminGroupMember(groupId: string, userId: string): Promise<void> {
  await http.del<null>(
    `/admin/groups/${encodeURIComponent(groupId)}/members/${encodeURIComponent(userId)}`
  )
}

// Changes a member's role (PATCH /admin/groups/{id}/members/{userID}). On
// success the BE returns the `AdminMemberEnvelope` shape; the editor
// refetches the list afterwards, so this returns void and only fail-fast
// asserts the envelope landed. Typed 422 codes: `group.last_owner`
// (demoting the sole owner) and `admin.member.invalid_role`.
export async function updateAdminGroupMemberRole(
  groupId: string,
  userId: string,
  role: GroupRole
): Promise<void> {
  const body = await http.patch<AdminMemberEnvelope>(
    `/admin/groups/${encodeURIComponent(groupId)}/members/${encodeURIComponent(userId)}`,
    { role }
  )
  if (!body.data?.id) {
    throw new Error(`Admin role-change response for "${groupId}" is missing its payload`)
  }
}

// Reads the active impersonation session for the current caller. The BE
// returns `{ active: false }` with no other fields when no session is in
// progress; the banner uses `active` as its sole render gate.
//
// Credential plane (#1968): the BE reports `active: true` ONLY when the
// request carries the impersonation token (the tenant JWT with `imp=true`) —
// a back-office operator token is dispatched to the plain back-office branch
// and reports `active: false`. The http client normally routes every /admin/*
// path to the back-office token, so inside an impersonated session it would
// probe with the wrong plane and the banner would never render. The http
// layer therefore credentials this path (and `end`) from the TENANT plane
// while an impersonation return slot is set — see `usesImpersonationCredential`
// in lib/http.ts. No flag is needed here: the routing is keyed off the slot.
//
// The endpoint sits on `RequireBackofficeAuthOrImpersonating` (#1785 Phase
// 5), so a plain tenant token — the vast majority of authenticated callers
// — gets a 401, NOT a 403. That 401 is a definitive "you are not signed
// into the back-office plane and not impersonating anyone" answer, not a
// session-expiry event, so:
//
//  - We pass `skipAuthRefresh: true` so the http client treats the 401 as
//    an application-level error instead of routing it through the
//    plane-aware refresh + redirect dance (which, for this path, would
//    bounce the tenant user to /backoffice/login because the path matches
//    `isBackofficePath`).
//  - We translate both 401 and 403 into an inactive state so the query
//    resolves cleanly for every authenticated user rather than parking in
//    an error state for the non-admin majority. Anything else (5xx,
//    network) still propagates as an error.
export async function getImpersonationState(signal?: AbortSignal): Promise<ImpersonationState> {
  try {
    return await http.get<ImpersonationState>("/admin/impersonation/current", {
      signal,
      skipAuthRefresh: true,
    })
  } catch (error) {
    if (error instanceof HttpError && (error.status === 401 || error.status === 403)) {
      return { active: false }
    }
    throw error
  }
}

// Starts an impersonation session (POST /admin/users/{id}/impersonate). The
// BE issues a fresh, short-lived (≤30m, non-refreshable) access token bound
// to the TARGET user plus an httpOnly marker refresh cookie; the response
// `user` is the target. On success the new tokens replace the admin's in
// localStorage and the impersonated user's id is recorded so the End / auto-
// expiry flows can route back to /admin/users/{id}. The caller then triggers
// a full-page reload so the app re-mounts as the target user.
//
// Typed 422 codes the caller branches on: `admin.impersonate.target_is_admin`,
// `admin.impersonate.target_blocked`, `admin.impersonate.nested`;
// 429 `admin.impersonate.rate_limited`.
export async function startImpersonation(userId: string): Promise<LoginResponse> {
  const body = await http.post<LoginResponse>(
    `/admin/users/${encodeURIComponent(userId)}/impersonate`,
    undefined
  )
  // A 200 without an access token is a malformed response — fail fast
  // rather than silently navigating into a tokenless (broken) session.
  if (!body.access_token) {
    throw new Error(`Impersonate response for "${userId}" is missing its access token`)
  }
  setAccessToken(body.access_token)
  if (body.csrf_token) setCsrfToken(body.csrf_token)
  // The `userId` path param is the authoritative impersonation target — it
  // is what the BE keyed the session on. `body.user?.id` is normally the
  // same value; falling back to `userId` on a (malformed) response that
  // lacks `user.id` is therefore deliberate and correct, never a guess.
  setImpersonationReturn({ targetUserId: body.user?.id ?? userId })
  return body
}

// The result of ending an impersonation session: just the impersonated
// user's id (or null when the slot was missing/malformed) so the hook can
// route back to that user's admin detail page. The raw LoginResponse is
// deliberately NOT returned — its tokens are already applied to storage
// here, and the slot is cleared atomically with the swap, so callers have
// nothing left to do with the envelope.
export interface EndImpersonationResult {
  targetUserId: string | null
}

// Ends the active impersonation session (POST /admin/impersonation/end). The
// BE self-validates the impersonation token off the Authorization header
// (tolerating an expired one) plus the httpOnly marker refresh cookie, and
// returns the OPERATOR's restored BACK-OFFICE session — Phase 5 moved end
// onto the back-office plane (#1785). `skipAuthRefresh` is critical: a 401
// from `end` itself must NOT kick off the normal refresh dance (the marker
// cookie is non-refreshable).
//
// The token swap writes the operator's back-office tokens through the
// back-office storage keys (NOT the tenant ones), and `clearAuth()` tears
// down the impersonated TENANT session: the imp token sitting in tenant
// storage is now blacklisted server-side, and although the next /admin/*
// request correctly reads the back-office token, the GLOBAL tenant
// AuthProvider still boots on the /admin/* page we hard-redirect to and
// would probe /auth/me with that stale token — a user-initiated 401 that
// the http client turns into a tenant /login "session expired" bounce,
// hijacking the intended return to the admin panel (#1968). Clearing it
// makes the boot probe a no-op (the query is `enabled: !!getAccessToken()`)
// so the operator lands cleanly on /admin/users/<targetUserId>. Nothing of
// value is lost: startImpersonation already overwrote any prior tenant
// session with the imp token at start, and the operator lives on the
// back-office plane now.
//
// The token swap, the return-target capture, and the tenant teardown all
// happen here, inside the mutationFn — so they are atomic with respect to
// React Query's call-site `onSuccess` callbacks (which are skipped if the
// caller component unmounts before the mutation settles). A missed callback
// can therefore never leave the admin live under the wrong identity or
// orphan the return-slot.
export async function endImpersonation(): Promise<EndImpersonationResult> {
  const body = await http.post<BackofficeImpersonationEndResponse>(
    "/admin/impersonation/end",
    undefined,
    { skipAuthRefresh: true }
  )
  if (!body.access_token) {
    throw new Error("Impersonation-end response is missing its access token")
  }
  // The end response restores the OPERATOR's back-office plane, so writes
  // go through the back-office storage keys — see the function comment.
  setBackofficeAccessToken(body.access_token)
  // BackofficeLoginResponse has no `csrf_token` field on the wire; the BE
  // rotates CSRF via the X-CSRF-Token response header which the http
  // client picks up and persists to back-office storage automatically.
  // Capture the return target BEFORE tearing down the tenant session
  // (clearAuth also clears the return slot) — see the function comment.
  const targetUserId = getImpersonationReturn()?.targetUserId ?? null
  clearAuth()
  return { targetUserId }
}

// A failed background job as the back office sees it (#1307): the group
// view's fields plus the tenant and group it belongs to.
export type AdminFailedJob = Schema<"apiserver.AdminFailedJobView"> & { id: string }
type AdminFailedJobListEnvelope = Schema<"apiserver.AdminFailedJobListEnvelope">

export interface AdminFailedJobsResult {
  jobs: AdminFailedJob[]
  meta: FailedJobListMeta
}

// Lists the failed jobs nobody retried or discarded, across every tenant,
// newest failure first. `type` and `tenantID` narrow the list.
export async function listAdminFailedJobs(
  params: AdminFailedJobsParams = {},
  signal?: AbortSignal
): Promise<AdminFailedJobsResult> {
  const query = new URLSearchParams(failedJobsQuery(params))
  if (params.type) query.set("type", params.type)
  if (params.tenantID) query.set("tenantID", params.tenantID)
  const qs = query.toString()
  const body = await http.get<AdminFailedJobListEnvelope>(
    qs ? `/admin/failed-jobs?${qs}` : "/admin/failed-jobs",
    { signal }
  )
  return { jobs: resolveFailedJobs(body.data), meta: body.meta ?? {} }
}

function adminFailedJobPath(jobType: string, id: string, action: "retry" | "discard"): string {
  return `/admin/failed-jobs/${encodeURIComponent(jobType)}/${encodeURIComponent(id)}/${action}`
}

// Puts a failed job back in its queue (204). 404 failed_job.not_found: the
// job is no longer failed; 409 failed_job.not_retryable: discard only.
export async function retryAdminFailedJob(jobType: string, id: string): Promise<void> {
  await http.post(adminFailedJobPath(jobType, id, "retry"))
}

// Marks a failed job discarded (204). The job keeps its row and error; it
// only leaves the failed list.
export async function discardAdminFailedJob(jobType: string, id: string): Promise<void> {
  await http.post(adminFailedJobPath(jobType, id, "discard"))
}

type AdminFailedJobBulkDiscardResponse = Schema<"apiserver.AdminFailedJobBulkDiscardResponse">

// How many jobs a bulk discard took, or would take on a dry run, in all and
// per job type (a type with none is left out).
export interface AdminFailedJobsBulkResult {
  discarded: number
  byType: Record<string, number>
}

async function postBulkDiscard(
  params: AdminFailedJobsBulkParams,
  dryRun: boolean,
  signal?: AbortSignal
): Promise<AdminFailedJobsBulkResult> {
  const query = new URLSearchParams({ failed_before: params.failedBefore })
  if (params.type) query.set("type", params.type)
  if (params.tenantID) query.set("tenantID", params.tenantID)
  if (dryRun) query.set("dry_run", "true")
  const body = await http.post<AdminFailedJobBulkDiscardResponse>(
    `/admin/failed-jobs/bulk-discard?${query.toString()}`,
    undefined,
    { signal }
  )
  return { discarded: body.meta?.discarded ?? 0, byType: body.meta?.by_type ?? {} }
}

// Counts the failed jobs a bulk discard with these filters would take, and
// discards nothing (#2946). 400 failed_job.invalid_failed_before: the date
// is in the future.
export function countAdminFailedJobsBefore(
  params: AdminFailedJobsBulkParams,
  signal?: AbortSignal
): Promise<AdminFailedJobsBulkResult> {
  return postBulkDiscard(params, true, signal)
}

// Discards every failed job of the filters that failed before the date.
// Platform admins only (403 admin.role_required otherwise).
export function bulkDiscardAdminFailedJobs(
  params: AdminFailedJobsBulkParams
): Promise<AdminFailedJobsBulkResult> {
  return postBulkDiscard(params, false)
}

// ---------------------------------------------------------------------------
// Tenant AI scan providers (#3169)
// ---------------------------------------------------------------------------

// The provider kinds a tenant may configure.
export const TENANT_AI_PROVIDER_KINDS = ["anthropic", "openai"] as const
export type TenantAIProviderKind = (typeof TENANT_AI_PROVIDER_KINDS)[number]

// The effort levels each kind takes (aivision.EffortLevels on the BE).
// Empty means the model's default.
export const TENANT_AI_EFFORT_LEVELS: Record<string, readonly string[]> = {
  anthropic: ["low", "medium", "high", "xhigh", "max"],
  openai: ["minimal", "low", "medium", "high"],
}

// One of a tenant's AI scan providers. The key itself is never returned:
// only whether one is set and its last four characters.
export interface TenantAIProvider {
  id: string
  kind: string
  model: string
  base_url: string
  effort: string
  api_key_set: boolean
  api_key_hint: string
}

// Where the providers of a tenant's scans come from: its own list, the
// server's provider, or nowhere (AI scanning is off for the tenant).
export type TenantAIVisionSource = "tenant" | "server" | "off" | "none"

// inherit: the server's provider; custom: the tenant's own; off: no AI
// scanning for the tenant, whatever the server has.
export type TenantAIVisionMode = "inherit" | "custom" | "off"

export interface TenantAIVision {
  // The stored revision; a save sends back the one its form was loaded with.
  revision: number
  mode: TenantAIVisionMode
  source: TenantAIVisionSource
  providers: TenantAIProvider[]
  server: { kind: string; model: string } | null
  // False when the operator does not let tenants set their own providers.
  tenant_providers_allowed: boolean
  // The tenant's groups may set their own providers, which then replace
  // the tenant's for scans in the group.
  groups_allowed: boolean
}

// One provider as the form sends it. An empty api_key keeps the stored key
// of the entry with the same id.
export interface TenantAIProviderInput {
  id?: string
  kind: string
  model: string
  base_url: string
  effort: string
  api_key: string
}

export interface TenantAIProviderTestResult {
  ok: boolean
  // "auth" | "timeout" | "unavailable" | "bad_response" | "invalid"
  error?: string
}

function aiVisionPath(tenantId: string): string {
  return `/admin/tenants/${encodeURIComponent(tenantId)}/ai-vision`
}

// Reads a tenant's AI scan providers (GET /admin/tenants/{id}/ai-vision).
export async function getAdminTenantAIVision(
  tenantId: string,
  signal?: AbortSignal
): Promise<TenantAIVision> {
  const body = await http.get<{ data?: TenantAIVision }>(aiVisionPath(tenantId), { signal })
  if (!body.data) throw new Error("Tenant AI settings response is missing its payload")
  return body.data
}

// Replaces a tenant's AI scan providers, in the order a scan tries them
// (PUT). An empty list hands the tenant back to the server's provider.
// 422 for an entry the server refuses (an unknown kind, a missing key, an
// endpoint that is not a public https URL); 403
// `admin.tenant.ai_providers_disabled` when the operator turned tenant
// providers off.
// 409 `admin.tenant.ai_vision_conflict` when someone saved after `revision`.
export async function putAdminTenantAIVision(
  tenantId: string,
  revision: number,
  mode: TenantAIVisionMode,
  providers: TenantAIProviderInput[],
  groupsAllowed?: boolean
): Promise<TenantAIVision> {
  const body = await http.put<{ data?: TenantAIVision }>(aiVisionPath(tenantId), {
    revision,
    mode,
    providers,
    ...(groupsAllowed === undefined ? {} : { groups_allowed: groupsAllowed }),
  })
  if (!body.data) throw new Error("Tenant AI settings response is missing its payload")
  return body.data
}

// Sends a small image through one provider as the form holds it (POST
// .../ai-vision/test). Spends a few vendor tokens.
export async function testAdminTenantAIProvider(
  tenantId: string,
  provider: TenantAIProviderInput
): Promise<TenantAIProviderTestResult> {
  const body = await http.post<{ data?: TenantAIProviderTestResult }>(
    `${aiVisionPath(tenantId)}/test`,
    { provider }
  )
  if (!body.data) throw new Error("Tenant AI test response is missing its payload")
  return body.data
}

// One model a provider offers.
export interface TenantAIModel {
  id: string
  display_name?: string
}

export interface TenantAIModelsResult {
  models: TenantAIModel[]
  // The codes of a provider test when the list could not be read.
  error?: string
}

// Asks one provider, as the form holds it, which models its key may use
// (POST .../ai-vision/models).
export async function listAdminTenantAIModels(
  tenantId: string,
  provider: TenantAIProviderInput
): Promise<TenantAIModelsResult> {
  const body = await http.post<{ data?: TenantAIModelsResult }>(
    `${aiVisionPath(tenantId)}/models`,
    { provider }
  )
  if (!body.data) throw new Error("Tenant AI models response is missing its payload")
  return body.data
}
