// TanStack Query keys for the admin slice. The admin surface is
// platform-wide (not group-scoped), so unlike the locations / commodities
// keys these are NOT keyed by a group slug — there is one global admin
// view per system administrator.
export interface AdminTenantsParams {
  page?: number
  perPage?: number
  q?: string
  sort?: string
  order?: "asc" | "desc"
}

// Per-tenant user listing params (GET /admin/tenants/{id}/users). The
// `isActive` tri-state mirrors the BE's `?is_active` filter: `true`
// (active only), `false` (inactive only), `undefined` (no filter).
export interface AdminTenantUsersParams {
  page?: number
  perPage?: number
  q?: string
  isActive?: boolean
  sort?: string
  order?: "asc" | "desc"
}

// Cross-tenant group listing params (GET /admin/groups). The detail
// page always pins `tenantID`; `status` is the optional exact-match
// filter the Groups tab exposes.
export interface AdminGroupsParams {
  tenantID?: string
  page?: number
  perPage?: number
  q?: string
  status?: "active" | "pending_deletion"
  sort?: string
  order?: "asc" | "desc"
}

// Cross-tenant failed-job listing params (GET /admin/failed-jobs, #1307).
export interface AdminFailedJobsParams {
  type?: string
  tenantID?: string
  page?: number
  perPage?: number
}

// The filter of a bulk discard (POST /admin/failed-jobs/bulk-discard,
// #2946): the jobs of the type and tenant that failed before the date.
export interface AdminFailedJobsBulkParams {
  type?: string
  tenantID?: string
  // A date (YYYY-MM-DD); the BE reads it as its midnight UTC.
  failedBefore: string
}

export const adminKeys = {
  all: ["admin"] as const,
  tenants: () => [...adminKeys.all, "tenants"] as const,
  tenantList: (params: AdminTenantsParams) => [...adminKeys.tenants(), "list", params] as const,
  tenantDetail: (id: string) => [...adminKeys.tenants(), "detail", id] as const,
  tenantAIVision: (id: string) => [...adminKeys.tenants(), "detail", id, "ai-vision"] as const,
  tenantUsers: (id: string, params: AdminTenantUsersParams) =>
    [...adminKeys.tenants(), "detail", id, "users", params] as const,
  groups: () => [...adminKeys.all, "groups"] as const,
  groupList: (params: AdminGroupsParams) => [...adminKeys.groups(), "list", params] as const,
  groupDetail: (id: string) => [...adminKeys.groups(), "detail", id] as const,
  // Members of one group (GET /admin/groups/{id}/members). Nested *under*
  // the `groupDetail` subtree so a mutation can invalidate the members
  // list and the detail header (which carries `member_count`) together —
  // and so the existing `[...groups(), "list"]`-scoped soft-delete
  // invalidation in `useDeleteAdminGroup` never touches it.
  groupMembers: (id: string) => [...adminKeys.groupDetail(id), "members"] as const,
  // Per-user admin detail (GET /admin/users/{id}). Keyed by the user id
  // so block/unblock mutations can invalidate exactly this entry.
  users: () => [...adminKeys.all, "users"] as const,
  userDetail: (id: string) => [...adminKeys.users(), "detail", id] as const,
  // Failed background jobs across tenants (#1307).
  failedJobs: () => [...adminKeys.all, "failed-jobs"] as const,
  failedJobList: (params: AdminFailedJobsParams) =>
    [...adminKeys.failedJobs(), "list", params] as const,
  // The dry-run count of a bulk discard (#2946).
  failedJobBulkCount: (params: AdminFailedJobsBulkParams) =>
    [...adminKeys.failedJobs(), "bulk-count", params] as const,
  impersonation: () => [...adminKeys.all, "impersonation"] as const,
  impersonationCurrent: () => [...adminKeys.impersonation(), "current"] as const,
}
