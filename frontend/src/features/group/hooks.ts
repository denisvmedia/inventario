import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query"

import type {
  TenantAIModelsResult,
  TenantAIProviderInput,
  TenantAIProviderTestResult,
  TenantAIVisionMode,
} from "@/features/admin/api"
import { authKeys } from "@/features/auth/keys"
import { customFieldKeys } from "@/features/customFields/keys"
import { intakeKeys } from "@/features/intake/keys"
import { itemTypeKeys } from "@/features/itemTypes/keys"

import {
  addCollectionSet,
  changeMemberRole,
  createGroup,
  createInvite,
  deleteGroup,
  getCollectionSet,
  getDeliveredDocumentScan,
  getGroup,
  getGroupAIVision,
  listGroupAIModels,
  putGroupAIVision,
  putDeliveredDocumentScan,
  testGroupAIProvider,
  leaveGroup,
  listGroups,
  listInvites,
  listMembers,
  removeCollectionSet,
  removeMember,
  resendInvite,
  revokeInvite,
  setHiddenSections,
  updateGroup,
  type CollectionSetRemoval,
  type CollectionSetResult,
  type CreatedGroup,
  type GroupAIVision,
  type CreateGroupRequest,
  type CreateInviteRequest,
  type DeleteGroupRequest,
  type GroupInvite,
  type GroupRole,
  type GroupSection,
  type ItemSetView,
  type LocationGroup,
  type MemberRow,
  type UpdateGroupRequest,
} from "./api"
import { groupKeys } from "./keys"

// Fetches the user's active groups. The list is cheap, doesn't change often,
// and is read by the GroupProvider, the GroupRequiredRoute guard, and the
// group switcher in the app shell — one cache entry serves all three.
export function useGroups() {
  return useQuery<LocationGroup[]>({
    queryKey: groupKeys.list(),
    queryFn: ({ signal }) => listGroups(signal),
  })
}

export function useGroup(groupId: string | undefined) {
  return useQuery<LocationGroup>({
    queryKey: groupKeys.detail(groupId ?? ""),
    queryFn: ({ signal }) => getGroup(groupId!, signal),
    enabled: !!groupId,
  })
}

type MembersList = MemberRow[]

// `select` lets callers (e.g. GroupSelector) subscribe to a derived value
// only — the full list still lives in the cache under a single key, but
// the consuming component re-renders only when its projection changes.
export function useMembers<TSelect = MembersList>(
  groupId: string | undefined,
  opts: { select?: (data: MembersList) => TSelect } = {}
) {
  return useQuery<MembersList, Error, TSelect>({
    queryKey: groupKeys.members(groupId ?? ""),
    queryFn: ({ signal }) => listMembers(groupId!, signal),
    enabled: !!groupId,
    select: opts.select,
  })
}

export function useInvites(groupId: string | undefined, opts: { enabled?: boolean } = {}) {
  return useQuery<Array<GroupInvite & { id?: string }>>({
    queryKey: groupKeys.invites(groupId ?? ""),
    queryFn: ({ signal }) => listInvites(groupId!, signal),
    enabled: !!groupId && (opts.enabled ?? true),
  })
}

// The Collection set (#1607) as the group holds it. Read by the group
// settings; every member may see it.
export function useCollectionSet(groupId: string | undefined) {
  return useQuery<ItemSetView>({
    queryKey: groupKeys.collectionSet(groupId ?? ""),
    queryFn: ({ signal }) => getCollectionSet(groupId!, signal),
    enabled: !!groupId,
  })
}

// --- Mutations -----------------------------------------------------------

// Creating a group: invalidate the list so the new entry appears in the
// sidebar / RootRedirect on next refetch. Caller is responsible for
// navigating to /g/{newSlug}.
//
// Under #1592, the backend's EnsureDefaultGroup auto-promotes the freshly
// created group to the user's `default_group_id` whenever they had none.
// Without invalidating the cached user, RootRedirect reads the pre-create
// `default_group_id=null` and bounces back to /no-group; refreshing
// `/auth/me` is what lets the post-create navigation actually land on the
// new group.
export function useCreateGroup() {
  const queryClient = useQueryClient()
  return useMutation<CreatedGroup, Error, CreateGroupRequest>({
    mutationFn: (req) => createGroup(req),
    onSuccess: async () => {
      // Await the refetch so that callers (NoGroupPage's onboarding flow,
      // CreateGroupPage's redirect) can safely navigate to "/" — the
      // RootRedirect guard reads `groups` synchronously, and a stale-cache
      // read while invalidation is still pending would bounce the user
      // straight back to /no-group. `invalidateQueries` resolves once the
      // refetch settles.
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: groupKeys.list() }),
        queryClient.invalidateQueries({ queryKey: authKeys.currentUser() }),
      ])
    },
  })
}

interface UpdateGroupVars {
  groupId: string
  patch: UpdateGroupRequest
}

export function useUpdateGroup() {
  const queryClient = useQueryClient()
  return useMutation<LocationGroup, Error, UpdateGroupVars>({
    mutationFn: ({ groupId, patch }) => updateGroup(groupId, patch),
    onSuccess: (group, { groupId }) => {
      queryClient.setQueryData(groupKeys.detail(groupId), group)
      queryClient.invalidateQueries({ queryKey: groupKeys.list() })
    },
  })
}

interface SetHiddenSectionsVars {
  groupId: string
  sections: readonly GroupSection[]
}

// The list query feeds the group context every page reads the setting
// from, so it is refetched as well as the detail being replaced.
export function useSetHiddenSections() {
  const queryClient = useQueryClient()
  return useMutation<LocationGroup, Error, SetHiddenSectionsVars>({
    mutationFn: ({ groupId, sections }) => setHiddenSections(groupId, sections),
    onSuccess: (group, { groupId }) => {
      queryClient.setQueryData(groupKeys.detail(groupId), group)
      queryClient.setQueryData<LocationGroup[]>(groupKeys.list(), (groups) =>
        groups?.map((g) => (g.id === groupId ? { ...g, ...group, id: g.id } : g))
      )
      void queryClient.invalidateQueries({ queryKey: groupKeys.list() })
    },
  })
}

interface CollectionSetVars {
  groupId: string
  // The group's slug, whose item type and custom field caches the change
  // makes stale.
  groupSlug: string
}

function useCollectionSetMutation<V extends CollectionSetVars>(
  mutate: (vars: V) => Promise<CollectionSetResult>
) {
  const queryClient = useQueryClient()
  return useMutation<CollectionSetResult, Error, V>({
    mutationFn: mutate,
    onSuccess: (result, { groupId }) => {
      queryClient.setQueryData(groupKeys.collectionSet(groupId), result.set)
    },
    // A failed add or remove may have changed part of the set, so the
    // caches are refreshed either way.
    onSettled: (_result, _error, { groupId, groupSlug }) => {
      void queryClient.invalidateQueries({ queryKey: groupKeys.collectionSet(groupId) })
      if (groupSlug) {
        void queryClient.invalidateQueries({ queryKey: itemTypeKeys.group(groupSlug) })
        void queryClient.invalidateQueries({ queryKey: customFieldKeys.group(groupSlug) })
      }
    },
  })
}

// Adds the Collection set to a group: its item types and custom fields.
export function useAddCollectionSet() {
  return useCollectionSetMutation<CollectionSetVars>(({ groupId }) => addCollectionSet(groupId))
}

interface RemoveCollectionSetVars extends CollectionSetVars {
  // What the confirmation listed as deleted; nothing else is.
  removal: CollectionSetRemoval
}

// Removes the Collection set: deletes what the confirmation listed of what
// it created and nothing uses.
export function useRemoveCollectionSet() {
  return useCollectionSetMutation<RemoveCollectionSetVars>(({ groupId, removal }) =>
    removeCollectionSet(groupId, removal)
  )
}

interface DeleteGroupVars extends DeleteGroupRequest {
  groupId: string
}

// On success the BE flips status to pending_deletion and the row eventually
// drops out of /groups. We blow away the entire group namespace so the
// sidebar + RootRedirect refetch immediately. Also refresh /auth/me — under
// #1592 the backend auto-promotes another membership to default once the
// purged group's FK cascade clears it, and RootRedirect needs the fresh
// default_group_id to land the user on the correct /g/<slug>.
export function useDeleteGroup() {
  const queryClient = useQueryClient()
  return useMutation<void, Error, DeleteGroupVars>({
    mutationFn: ({ groupId, confirm_word, password }) =>
      deleteGroup(groupId, { confirm_word, password }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: groupKeys.all })
      queryClient.invalidateQueries({ queryKey: authKeys.currentUser() })
    },
  })
}

// Leaving a group can flip the user's default_group_id (#1592 auto-promote
// or clear-when-zero). Refresh /auth/me alongside the groups list so the
// next render sees the post-leave state.
export function useLeaveGroup() {
  const queryClient = useQueryClient()
  return useMutation<void, Error, { groupId: string }>({
    mutationFn: ({ groupId }) => leaveGroup(groupId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: groupKeys.all })
      queryClient.invalidateQueries({ queryKey: authKeys.currentUser() })
    },
  })
}

interface ChangeRoleVars {
  groupId: string
  memberUserId: string
  role: GroupRole
}

export function useChangeMemberRole() {
  const queryClient = useQueryClient()
  return useMutation<void, Error, ChangeRoleVars>({
    mutationFn: ({ groupId, memberUserId, role }) => changeMemberRole(groupId, memberUserId, role),
    // Also after a refusal: it means that the roles on the page are old.
    onSettled: (_void, _err, { groupId }) => {
      queryClient.invalidateQueries({ queryKey: groupKeys.members(groupId) })
    },
  })
}

interface RemoveMemberVars {
  groupId: string
  memberUserId: string
}

export function useRemoveMember() {
  const queryClient = useQueryClient()
  return useMutation<void, Error, RemoveMemberVars>({
    mutationFn: ({ groupId, memberUserId }) => removeMember(groupId, memberUserId),
    onSettled: (_void, _err, { groupId }) => {
      queryClient.invalidateQueries({ queryKey: groupKeys.members(groupId) })
    },
  })
}

export function useCreateInvite() {
  const queryClient = useQueryClient()
  return useMutation<
    GroupInvite & { id?: string },
    Error,
    { groupId: string } & CreateInviteRequest
  >({
    mutationFn: ({ groupId, ...req }) => createInvite(groupId, req),
    onSuccess: (_invite, { groupId }) => {
      queryClient.invalidateQueries({ queryKey: groupKeys.invites(groupId) })
    },
  })
}

interface ResendInviteVars {
  groupId: string
  inviteId: string
}

export function useResendInvite() {
  const queryClient = useQueryClient()
  return useMutation<GroupInvite & { id?: string }, Error, ResendInviteVars>({
    mutationFn: ({ groupId, inviteId }) => resendInvite(groupId, inviteId),
    onSuccess: (_invite, { groupId }) => {
      queryClient.invalidateQueries({ queryKey: groupKeys.invites(groupId) })
    },
  })
}

interface RevokeInviteVars {
  groupId: string
  inviteId: string
}

export function useRevokeInvite() {
  const queryClient = useQueryClient()
  return useMutation<void, Error, RevokeInviteVars>({
    mutationFn: ({ groupId, inviteId }) => revokeInvite(groupId, inviteId),
    onSuccess: (_void, { groupId }) => {
      queryClient.invalidateQueries({ queryKey: groupKeys.invites(groupId) })
    },
  })
}

// A group's own AI scan settings (#3169), for its admins.
export function useGroupAIVision(groupId: string, { enabled = true }: { enabled?: boolean } = {}) {
  return useQuery<GroupAIVision>({
    queryKey: groupKeys.aiVision(groupId),
    queryFn: ({ signal }) => getGroupAIVision(groupId, signal),
    enabled: enabled && !!groupId,
  })
}

export function useDeliveredDocumentScan(groupId: string) {
  return useQuery({
    queryKey: groupKeys.deliveredDocumentScan(groupId),
    queryFn: ({ signal }) => getDeliveredDocumentScan(groupId, signal),
    enabled: !!groupId,
  })
}

export function useSaveDeliveredDocumentScan(groupId: string) {
  const queryClient = useQueryClient()
  const queryKey = groupKeys.deliveredDocumentScan(groupId)
  return useMutation({
    mutationFn: (enabled: boolean) => putDeliveredDocumentScan(groupId, enabled),
    onSuccess: async (data) => {
      await queryClient.cancelQueries({ queryKey })
      queryClient.setQueryData(queryKey, data)
    },
  })
}

// Saves a group's AI settings. Whether AI scanning is available in the
// group may change, so the group's intake limits are read again.
export function useSaveGroupAIVision(groupId: string, groupSlug: string | null) {
  const queryClient = useQueryClient()
  return useMutation<
    GroupAIVision,
    Error,
    { revision: number; mode: TenantAIVisionMode; providers: TenantAIProviderInput[] }
  >({
    mutationFn: ({ revision, mode, providers }) =>
      putGroupAIVision(groupId, revision, mode, providers),
    // A GET that started before the save must not replace its answer.
    onSuccess: async (data) => {
      await queryClient.cancelQueries({ queryKey: groupKeys.aiVision(groupId) })
      queryClient.setQueryData(groupKeys.aiVision(groupId), data)
      void queryClient.invalidateQueries({ queryKey: groupKeys.deliveredDocumentScan(groupId) })
      if (groupSlug) void queryClient.invalidateQueries({ queryKey: intakeKeys.limits(groupSlug) })
    },
    onError: () => queryClient.invalidateQueries({ queryKey: groupKeys.aiVision(groupId) }),
  })
}

export function useTestGroupAIProvider(groupId: string) {
  return useMutation<TenantAIProviderTestResult, Error, TenantAIProviderInput>({
    mutationFn: (provider) => testGroupAIProvider(groupId, provider),
  })
}

export function useListGroupAIModels(groupId: string) {
  return useMutation<TenantAIModelsResult, Error, TenantAIProviderInput>({
    mutationFn: (provider) => listGroupAIModels(groupId, provider),
  })
}
