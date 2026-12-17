import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query"

import { useOptionalBackofficeAuth } from "@/features/backoffice/auth/context"
import { clearBackofficeAuth } from "@/features/backoffice/auth/storage"
import { clearAuth } from "@/lib/auth-storage"
import { hardRedirect } from "@/lib/navigation"

import {
  addAdminGroupMember,
  bulkDiscardAdminFailedJobs,
  countAdminFailedJobsBefore,
  discardAdminFailedJob,
  listAdminFailedJobs,
  retryAdminFailedJob,
  blockAdminUser,
  createAdminTenant,
  deleteAdminTenant,
  endImpersonation,
  getAdminGroup,
  getAdminTenant,
  getAdminTenantAIVision,
  putAdminTenantAIVision,
  testAdminTenantAIProvider,
  listAdminTenantAIModels,
  getAdminUser,
  getImpersonationState,
  listAdminGroupMembers,
  listAdminGroups,
  listAdminTenants,
  listAdminTenantUsers,
  reactivateAdminTenant,
  removeAdminGroupMember,
  softDeleteAdminGroup,
  startImpersonation,
  suspendAdminTenant,
  unblockAdminUser,
  updateAdminGroupMemberRole,
  updateAdminTenant,
  type AdminAddMemberRequest,
  type AdminBlockRequest,
  type AdminFailedJob,
  type AdminFailedJobsBulkResult,
  type AdminFailedJobsResult,
  type AdminGroupDetail,
  type AdminGroupMember,
  type AdminGroupsResult,
  type AdminTenant,
  type TenantAIProviderInput,
  type TenantAIProviderTestResult,
  type TenantAIModelsResult,
  type TenantAIVision,
  type TenantAIVisionMode,
  type AdminTenantCreateRequest,
  type AdminTenantsResult,
  type AdminTenantStatusRequest,
  type AdminTenantUpdateRequest,
  type AdminTenantUsersResult,
  type AdminUnblockRequest,
  type AdminUserDetail,
  type AdminUserView,
  type EndImpersonationResult,
  type GroupRole,
  type LoginResponse,
} from "./api"
import {
  adminKeys,
  type AdminFailedJobsBulkParams,
  type AdminFailedJobsParams,
  type AdminGroupsParams,
  type AdminTenantsParams,
  type AdminTenantUsersParams,
} from "./keys"

interface QueryOptions {
  // Gate the query. The admin endpoints 401/403 for non-back-office
  // callers (Phase 3 hardened /admin/* to require a back-office plane
  // token), so the hooks default to firing only when the caller is
  // signed into the back-office plane — pass `enabled: false` to
  // suppress further (e.g. while a parent guard is still resolving).
  enabled?: boolean
}

// useIsBackofficeAuthed reports whether the current browser is signed
// into the back-office plane. Used to gate admin queries so they never
// fire a guaranteed-401 request from outside the /admin/* subtree (e.g.
// from the tenant shell, where the back-office provider isn't mounted).
// `useOptionalBackofficeAuth` returns undefined when the provider is
// absent, which correctly reads as "not authenticated" for the gate.
function useIsBackofficeAuthed(): boolean {
  const ctx = useOptionalBackofficeAuth()
  return !!ctx?.isAuthenticated
}

// Lists tenants for the admin Tenants page. Defaults to enabled only for
// system admins so a non-admin who somehow mounts the page doesn't fire a
// guaranteed-403 request.
export function useAdminTenants(
  params: AdminTenantsParams = {},
  { enabled = true }: QueryOptions = {}
) {
  const isBackofficeAuthed = useIsBackofficeAuthed()
  return useQuery<AdminTenantsResult>({
    queryKey: adminKeys.tenantList(params),
    queryFn: ({ signal }) => listAdminTenants(params, signal),
    enabled: enabled && isBackofficeAuthed,
  })
}

// Reads a single tenant for the admin Tenant detail page header. Like
// useAdminTenants this is gated on is_system_admin — a non-admin who
// somehow deep-links the page never fires a guaranteed-403 request.
export function useAdminTenant(tenantId: string, { enabled = true }: QueryOptions = {}) {
  const isBackofficeAuthed = useIsBackofficeAuthed()
  return useQuery<AdminTenant>({
    queryKey: adminKeys.tenantDetail(tenantId),
    queryFn: ({ signal }) => getAdminTenant(tenantId, signal),
    enabled: enabled && isBackofficeAuthed && !!tenantId,
  })
}

// useIsPlatformAdmin reports whether the signed-in operator holds the
// platform_admin role. Tenant writes require it (a support_agent gets 403
// `admin.role_required`), so the pages hide those actions from everyone
// else rather than offer a button that can only fail.
export function useIsPlatformAdmin(): boolean {
  const ctx = useOptionalBackofficeAuth()
  return ctx?.user?.role === "platform_admin"
}

// Writes a tenant row a mutation returned into the detail cache and marks
// the tenant lists stale. Only the list keys are invalidated: invalidating
// the detail key as well would refetch it under an active observer and race
// the setQueryData (see useDeleteAdminGroup).
function storeTenant(qc: ReturnType<typeof useQueryClient>, tenant: AdminTenant) {
  if (tenant.id) {
    qc.setQueryData(adminKeys.tenantDetail(tenant.id), tenant)
  }
  qc.invalidateQueries({ queryKey: [...adminKeys.tenants(), "list"] })
}

// Creates a tenant from the Tenants page. Errors surface to the caller so
// the dialog can place field errors and the 409 slug / domain codes.
export function useCreateAdminTenant() {
  const qc = useQueryClient()
  return useMutation<AdminTenant, Error, AdminTenantCreateRequest>({
    mutationFn: (payload) => createAdminTenant(payload),
    onSuccess: (tenant) => storeTenant(qc, tenant),
  })
}

// Edits a tenant's name, slug or domain from the Tenant detail page.
export function useUpdateAdminTenant(tenantId: string) {
  const qc = useQueryClient()
  return useMutation<AdminTenant, Error, AdminTenantUpdateRequest>({
    mutationFn: (payload) => updateAdminTenant(tenantId, payload),
    onSuccess: (tenant) => storeTenant(qc, tenant),
  })
}

// Suspending or reactivating a tenant changes its row and, for a
// suspension, ends every session of its users, so the per-user admin
// details (which carry the session count) are marked stale too.
function useTenantStatusMutation(
  tenantId: string,
  call: (tenantId: string, payload: AdminTenantStatusRequest) => Promise<AdminTenant>
) {
  const qc = useQueryClient()
  return useMutation<AdminTenant, Error, AdminTenantStatusRequest>({
    mutationFn: (payload) => call(tenantId, payload),
    onSuccess: (tenant) => {
      storeTenant(qc, tenant)
      qc.invalidateQueries({ queryKey: adminKeys.users() })
    },
  })
}

// Suspends a tenant. Typed 422 codes reach the caller's dialog.
export function useSuspendAdminTenant(tenantId: string) {
  return useTenantStatusMutation(tenantId, suspendAdminTenant)
}

// Reactivates a suspended or inactive tenant.
export function useReactivateAdminTenant(tenantId: string) {
  return useTenantStatusMutation(tenantId, reactivateAdminTenant)
}

// Starts deleting a tenant and everything in it; the tenant is suspended
// until the background deletion removes it. The mutation variable carries
// the slug the operator typed, which the BE checks. On success the detail
// entry is dropped (the page navigates away) and the tenant, user and group
// lists are marked stale: the tenant's users are signed out, and its users
// and groups go with it.
export function useDeleteAdminTenant(tenantId: string) {
  const qc = useQueryClient()
  return useMutation<AdminTenant, Error, string>({
    mutationFn: (confirmSlug) => deleteAdminTenant(tenantId, confirmSlug),
    onSuccess: () => {
      qc.removeQueries({ queryKey: adminKeys.tenantDetail(tenantId) })
      qc.invalidateQueries({ queryKey: [...adminKeys.tenants(), "list"] })
      qc.invalidateQueries({ queryKey: adminKeys.groups() })
      qc.invalidateQueries({ queryKey: adminKeys.users() })
    },
  })
}

// Lists the users in one tenant for the Tenant detail Users tab.
export function useAdminTenantUsers(
  tenantId: string,
  params: AdminTenantUsersParams = {},
  { enabled = true }: QueryOptions = {}
) {
  const isBackofficeAuthed = useIsBackofficeAuthed()
  return useQuery<AdminTenantUsersResult>({
    queryKey: adminKeys.tenantUsers(tenantId, params),
    queryFn: ({ signal }) => listAdminTenantUsers(tenantId, params, signal),
    enabled: enabled && isBackofficeAuthed && !!tenantId,
  })
}

// Lists location groups for the Tenant detail Groups tab. The caller
// pins `tenantID` in `params` so the listing is tenant-scoped.
export function useAdminGroups(
  params: AdminGroupsParams = {},
  { enabled = true }: QueryOptions = {}
) {
  const isBackofficeAuthed = useIsBackofficeAuthed()
  return useQuery<AdminGroupsResult>({
    queryKey: adminKeys.groupList(params),
    queryFn: ({ signal }) => listAdminGroups(params, signal),
    enabled: enabled && isBackofficeAuthed,
  })
}

// Reads a single location group for the admin Group detail page header.
// Like useAdminTenant this is gated on is_system_admin so a non-admin who
// somehow deep-links the page never fires a guaranteed-403 request.
export function useAdminGroup(groupId: string, { enabled = true }: QueryOptions = {}) {
  const isBackofficeAuthed = useIsBackofficeAuthed()
  return useQuery<AdminGroupDetail>({
    queryKey: adminKeys.groupDetail(groupId),
    queryFn: ({ signal }) => getAdminGroup(groupId, signal),
    enabled: enabled && isBackofficeAuthed && !!groupId,
  })
}

// Soft-deletes a location group from the admin Group detail page. On
// success the BE echoes the post-transition (pending_deletion) row; we
// write it straight into the detail cache so the page flips read-only
// without a refetch, and invalidate the cross-tenant group LIST queries so
// the status badge there refreshes too. The mutation surfaces errors to
// the caller (via `isError` / `error`) so the page can show a failure
// notice; an idempotent re-delete returns HTTP 200 and resolves cleanly.
export function useDeleteAdminGroup() {
  const qc = useQueryClient()
  return useMutation<AdminGroupDetail, Error, string>({
    mutationFn: (groupId) => softDeleteAdminGroup(groupId),
    onSuccess: (group) => {
      if (group.id) {
        qc.setQueryData(adminKeys.groupDetail(group.id), group)
      }
      // Invalidate only the LIST queries, not the whole `groups()`
      // subtree: a blanket invalidate would also mark the detail query
      // (a child key) stale and — because the detail page is an active
      // observer — immediately refetch it, racing the `setQueryData`
      // above and flipping the page back to the pre-delete row. Using
      // the shared key factory plus the `"list"` prefix scopes the
      // invalidation to list keys without hardcoding queryKey positions.
      qc.invalidateQueries({
        queryKey: [...adminKeys.groups(), "list"],
      })
    },
  })
}

// Lists the members of one location group for the membership editor on
// the admin Group detail page. Gated on is_system_admin like the sibling
// reads — a non-admin who somehow deep-links the page never fires a
// guaranteed-403 request.
export function useAdminGroupMembers(groupId: string, { enabled = true }: QueryOptions = {}) {
  const isBackofficeAuthed = useIsBackofficeAuthed()
  return useQuery<AdminGroupMember[]>({
    queryKey: adminKeys.groupMembers(groupId),
    queryFn: ({ signal }) => listAdminGroupMembers(groupId, signal),
    enabled: enabled && isBackofficeAuthed && !!groupId,
  })
}

// Invalidates the two queries an add / remove / role-change mutation
// affects: the members list itself, and the group-detail header (whose
// `member_count` stat drifts the moment the roster changes). Both keys
// sit under the `groupDetail(groupId)` subtree, so a single invalidate of
// that prefix would catch them — but invalidating the precise keys keeps
// the intent explicit and matches the targeted style of useDeleteAdminGroup.
function invalidateGroupMembership(qc: ReturnType<typeof useQueryClient>, groupId: string) {
  qc.invalidateQueries({ queryKey: adminKeys.groupMembers(groupId) })
  qc.invalidateQueries({ queryKey: adminKeys.groupDetail(groupId) })
}

// Adds a user to a group. On success the members list and the group-detail
// header are invalidated so the roster and the `member_count` stat both
// re-fetch. Errors surface to the caller (`isError` / `error`) so the
// editor's add dialog can branch on the typed 422 codes.
export function useAddAdminGroupMember(groupId: string) {
  const qc = useQueryClient()
  return useMutation<void, Error, AdminAddMemberRequest>({
    mutationFn: (payload) => addAdminGroupMember(groupId, payload),
    onSuccess: () => invalidateGroupMembership(qc, groupId),
  })
}

// Removes a user from a group — symmetric to useAddAdminGroupMember. The
// mutation variable is the target user's id.
export function useRemoveAdminGroupMember(groupId: string) {
  const qc = useQueryClient()
  return useMutation<void, Error, string>({
    mutationFn: (userId) => removeAdminGroupMember(groupId, userId),
    onSuccess: () => invalidateGroupMembership(qc, groupId),
  })
}

// Changes a member's role. The mutation variable carries both the target
// user id and the new role; on success the same two queries are
// invalidated (a role change does not move `member_count`, but the
// detail-query invalidation is harmless and keeps the helper uniform).
export function useUpdateAdminGroupMemberRole(groupId: string) {
  const qc = useQueryClient()
  return useMutation<void, Error, { userId: string; role: GroupRole }>({
    mutationFn: ({ userId, role }) => updateAdminGroupMemberRole(groupId, userId, role),
    onSuccess: () => invalidateGroupMembership(qc, groupId),
  })
}

// Reads a single user's full admin detail for the Admin user detail page.
// Gated on is_system_admin like the other admin reads — a non-admin who
// somehow deep-links the page never fires a guaranteed-403 request.
export function useAdminUser(userId: string, { enabled = true }: QueryOptions = {}) {
  const isBackofficeAuthed = useIsBackofficeAuthed()
  return useQuery<AdminUserDetail>({
    queryKey: adminKeys.userDetail(userId),
    queryFn: ({ signal }) => getAdminUser(userId, signal),
    enabled: enabled && isBackofficeAuthed && !!userId,
  })
}

// Patches the cached user-detail entry with the authoritative account
// state returned by a block / unblock mutation. Writing the fresh value into
// the cache *before* invalidating closes the window where the detail page
// would otherwise read the stale pre-mutation value between dropping its
// optimistic flag and the refetch settling (no Blocked→Active→Blocked
// badge flash). The block/unblock endpoints return an `AdminUserView`
// (a narrower identity view) — only `is_active` and
// `awaits_email_confirmation` are merged.
function patchUserDetailActive(
  qc: ReturnType<typeof useQueryClient>,
  userId: string,
  view: AdminUserView
) {
  qc.setQueryData<AdminUserDetail>(adminKeys.userDetail(userId), (prev) =>
    prev
      ? {
          ...prev,
          is_active: view.is_active,
          awaits_email_confirmation: view.awaits_email_confirmation,
        }
      : prev
  )
}

// Blocks a user. On success the authoritative `is_active` from the
// mutation response is written straight into the user-detail cache, then
// the entry is invalidated so the identity card also re-fetches the
// session count; the tenant-scoped user listings are invalidated too
// since the blocked row's state changes there as well. The page applies
// an optimistic badge flip only to bridge the in-flight / rollback
// window — these hooks own the post-success cache state.
export function useBlockAdminUser(userId: string) {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (payload: AdminBlockRequest) => blockAdminUser(userId, payload),
    onSuccess: (view) => {
      patchUserDetailActive(qc, userId, view)
      qc.invalidateQueries({ queryKey: adminKeys.userDetail(userId) })
      qc.invalidateQueries({ queryKey: adminKeys.tenants() })
    },
  })
}

// Unblocks a user — symmetric to useBlockAdminUser.
export function useUnblockAdminUser(userId: string) {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (payload: AdminUnblockRequest) => unblockAdminUser(userId, payload),
    onSuccess: (view) => {
      patchUserDetailActive(qc, userId, view)
      qc.invalidateQueries({ queryKey: adminKeys.userDetail(userId) })
      qc.invalidateQueries({ queryKey: adminKeys.tenants() })
    },
  })
}

// Starts an impersonation session for a target user. No cache work — a
// successful start is immediately followed by a full-page reload (the app
// re-mounts as the target user, rebuilding every cache), so invalidating
// React Query keys here would be pointless. The page consumes `isPending`
// to gate the confirm dialog and `error` to surface a typed 422/429 banner.
//
// The post-success hard reload lives in the hook-level `onSuccess` (not a
// call-site one): hook-level callbacks always run, whereas a call-site
// `mutate(vars, { onSuccess })` is silently skipped if the calling
// component unmounts before the mutation settles — which would leave the
// app live under the target's tokens but still rendering the admin UI.
export function useStartImpersonation() {
  return useMutation<LoginResponse, Error, string>({
    mutationFn: (userId) => startImpersonation(userId),
    meta: { changesIdentity: true },
    onSuccess: () => hardRedirect("/"),
  })
}

// Ends the active impersonation session. Like the start hook this does no
// cache work — the hook-level callbacks perform a full-page reload, which
// rebuilds the cache from scratch.
//
// Both side effects are hook-level for the same reason as
// useStartImpersonation: a call-site callback would be skipped on unmount,
// stranding the operator on a half-swapped identity. On success we route
// to the impersonated user's admin detail page (or the admin landing if
// the slot was missing); on failure the operator's back-office session is
// unrecoverable from the FE, so we clear BOTH planes (the impersonation
// token in tenant storage is stale, and the back-office state is what
// matters here) and bounce to /backoffice/login with the `session_expired`
// reason — Phase 5/6 moved end onto the back-office plane (#1785), so the
// recovery surface is the back-office login screen, not the tenant /login.
export function useEndImpersonation() {
  return useMutation<EndImpersonationResult, Error, void>({
    mutationFn: () => endImpersonation(),
    meta: { changesIdentity: true },
    onSuccess: (result) =>
      hardRedirect(
        result.targetUserId
          ? "/admin/users/" + encodeURIComponent(result.targetUserId)
          : "/admin/tenants"
      ),
    onError: () => {
      // Clear both planes: the tenant slot held the impersonation token
      // which is now stale, and the back-office plane is the actual
      // identity we failed to restore.
      clearAuth()
      clearBackofficeAuth()
      hardRedirect("/backoffice/login?reason=session_expired")
    },
  })
}

// Reads the active impersonation session. Unlike useAdminTenants this is
// NOT gated on is_system_admin: an impersonated (non-admin) browser still
// needs to see the banner, and GET /admin/impersonation/current is the
// one /admin/* endpoint reachable from inside an impersonation session.
export function useImpersonationState({ enabled = true }: QueryOptions = {}) {
  return useQuery({
    queryKey: adminKeys.impersonationCurrent(),
    queryFn: ({ signal }) => getImpersonationState(signal),
    enabled,
    // Impersonation state changes on the order of minutes and a session
    // has a hard ≤30m expiry, so a 5m staleTime with no refocus refetch
    // is plenty — this avoids hammering the endpoint with a guaranteed
    // 403 on every tab refocus for the non-admin majority.
    staleTime: 5 * 60 * 1000,
    refetchOnWindowFocus: false,
  })
}

// Lists failed background jobs across tenants for the admin Failed jobs
// page (#1307). Gated on the back-office session like the sibling reads.
export function useAdminFailedJobs(
  params: AdminFailedJobsParams = {},
  { enabled = true }: QueryOptions = {}
) {
  const isBackofficeAuthed = useIsBackofficeAuthed()
  return useQuery<AdminFailedJobsResult>({
    queryKey: adminKeys.failedJobList(params),
    queryFn: ({ signal }) => listAdminFailedJobs(params, signal),
    enabled: enabled && isBackofficeAuthed,
  })
}

type FailedJobRef = Pick<AdminFailedJob, "id" | "job_type">

// Retry and discard both refetch the list when they settle: the job leaves
// it on success, and a 404 means someone else already acted on it.
export function useRetryAdminFailedJob() {
  const qc = useQueryClient()
  return useMutation<void, Error, FailedJobRef>({
    mutationFn: (job) => retryAdminFailedJob(job.job_type ?? "", job.id),
    onSettled: () => qc.invalidateQueries({ queryKey: adminKeys.failedJobs() }),
  })
}

export function useDiscardAdminFailedJob() {
  const qc = useQueryClient()
  return useMutation<void, Error, FailedJobRef>({
    mutationFn: (job) => discardAdminFailedJob(job.job_type ?? "", job.id),
    onSettled: () => qc.invalidateQueries({ queryKey: adminKeys.failedJobs() }),
  })
}

// The dry-run count of a bulk discard (#2946), read while the dialog has a
// date. Always fresh: the count is what the operator confirms.
export function useAdminFailedJobsBulkCount(
  params: AdminFailedJobsBulkParams,
  { enabled = true }: QueryOptions = {}
) {
  const isBackofficeAuthed = useIsBackofficeAuthed()
  return useQuery<AdminFailedJobsBulkResult>({
    queryKey: adminKeys.failedJobBulkCount(params),
    queryFn: ({ signal }) => countAdminFailedJobsBefore(params, signal),
    enabled: enabled && isBackofficeAuthed && params.failedBefore !== "",
    staleTime: 0,
    gcTime: 0,
    retry: false,
  })
}

// Discards in bulk and refetches the list when it settles. The dry-run
// count is left alone: the dialog closes on success and counts again on
// its next open.
export function useBulkDiscardAdminFailedJobs() {
  const qc = useQueryClient()
  return useMutation<AdminFailedJobsBulkResult, Error, AdminFailedJobsBulkParams>({
    mutationFn: (params) => bulkDiscardAdminFailedJobs(params),
    onSettled: () => qc.invalidateQueries({ queryKey: [...adminKeys.failedJobs(), "list"] }),
  })
}

// A tenant's AI scan providers (#3169).
export function useAdminTenantAIVision(tenantId: string, { enabled = true }: QueryOptions = {}) {
  const isBackofficeAuthed = useIsBackofficeAuthed()
  return useQuery<TenantAIVision>({
    queryKey: adminKeys.tenantAIVision(tenantId),
    queryFn: ({ signal }) => getAdminTenantAIVision(tenantId, signal),
    enabled: enabled && isBackofficeAuthed && !!tenantId,
  })
}

// Saves a tenant's AI scan providers and stores the answer in the cache.
export function useSaveAdminTenantAIVision(tenantId: string) {
  const qc = useQueryClient()
  return useMutation<
    TenantAIVision,
    Error,
    {
      revision: number
      mode: TenantAIVisionMode
      providers: TenantAIProviderInput[]
      groups_allowed?: boolean
    }
  >({
    mutationFn: ({ revision, mode, providers, groups_allowed }) =>
      putAdminTenantAIVision(tenantId, revision, mode, providers, groups_allowed),
    // A GET that started before the save must not replace its answer.
    onSuccess: async (data) => {
      await qc.cancelQueries({ queryKey: adminKeys.tenantAIVision(tenantId) })
      qc.setQueryData(adminKeys.tenantAIVision(tenantId), data)
    },
    // A conflict means the stored settings moved on: read them again, so
    // the form can offer them.
    onError: () => qc.invalidateQueries({ queryKey: adminKeys.tenantAIVision(tenantId) }),
  })
}

// Tests one provider as the form holds it.
export function useTestAdminTenantAIProvider(tenantId: string) {
  return useMutation<TenantAIProviderTestResult, Error, TenantAIProviderInput>({
    mutationFn: (provider) => testAdminTenantAIProvider(tenantId, provider),
  })
}

// Lists the models one provider offers, as the form holds it.
export function useListAdminTenantAIModels(tenantId: string) {
  return useMutation<TenantAIModelsResult, Error, TenantAIProviderInput>({
    mutationFn: (provider) => listAdminTenantAIModels(tenantId, provider),
  })
}
