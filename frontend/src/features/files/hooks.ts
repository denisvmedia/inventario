import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query"

import { commodityKeys } from "@/features/commodities/keys"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { tagKeys } from "@/features/tags/keys"
import { useInvalidateTrash } from "@/features/trash/hooks"

import {
  attachFile,
  bulkDeleteFiles,
  bulkReclassifyFiles,
  bulkUpdateFileTags,
  deleteFile,
  detachFile,
  getCategoryCounts,
  getFile,
  listFileDuplicates,
  listFiles,
  updateFile,
  uploadFile,
  type AttachFileRequest,
  type BulkDeleteResult,
  type FileBulkResult,
  type FileBulkTagsChange,
  type FileCategory,
  type FileCategoryCounts,
  type FileEntity,
  type ListFilesOptions,
  type ListedFile,
  type UpdateFileRequest,
  type UploadResult,
  type URLData,
} from "./api"
import { fileKeys } from "./keys"

interface QueryOptions {
  enabled?: boolean
}

export function useFiles(opts: ListFilesOptions = {}, query: QueryOptions = {}) {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const enabled = query.enabled ?? true
  return useQuery<{ files: ListedFile[]; total: number }>({
    queryKey: fileKeys.list(slug, opts),
    queryFn: ({ signal }) => listFiles({ ...opts, signal }),
    enabled,
    // Never leave an Attach action for a previous search or page enabled.
    placeholderData: opts.picker ? undefined : (prev) => prev,
  })
}

export function useFileCategoryCounts(
  opts: Omit<ListFilesOptions, "category" | "page" | "perPage"> = {},
  { enabled = true }: QueryOptions = {}
) {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  return useQuery<FileCategoryCounts>({
    queryKey: fileKeys.categoryCounts(slug, opts),
    queryFn: ({ signal }) => getCategoryCounts({ ...opts, signal }),
    enabled,
    placeholderData: (prev) => prev,
  })
}

export function useFile(id: string | undefined, { enabled = true }: QueryOptions = {}) {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  return useQuery<{ file: FileEntity & { id: string }; signedUrl?: URLData }>({
    queryKey: fileKeys.detail(slug, id ?? ""),
    queryFn: ({ signal }) => {
      if (!id) throw new Error("useFile called without an id")
      return getFile(id, signal)
    },
    // Note: we deliberately do NOT gate this on `!!slug`. The http
    // client's group rewrite uses the URL slug, not the GroupProvider
    // state, so a fetch that fires before the provider resolves still
    // hits the right endpoint. The brief empty-slug cache entry the
    // first render creates is overwritten by the next render's keyed
    // entry once `slug` populates — same pattern useFiles uses, and
    // gating it broke the FileEditPage form-reset path because the
    // GroupProvider/test timing in JSDOM races the polling waitFor.
    enabled: enabled && !!id,
  })
}

// invalidateAll wipes the entire files namespace for the active group.
// Used after any mutation since list queries can be sliced by category +
// search + tags + type combinations and a focused invalidation would
// miss the cached permutations the user can switch back to. File writes
// can auto-create file tags and change their usage counts, so the group's
// tag queries are refreshed with them. A file that is uploaded to an item,
// moved to Trash or filed under another category can change which items
// have a photo and the cover they show, so the item queries (the No photo
// list and the inbox checks among them) are refreshed too.
function useInvalidate() {
  const qc = useQueryClient()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  return {
    all: () =>
      Promise.all([
        qc.invalidateQueries({ queryKey: fileKeys.group(slug) }),
        qc.invalidateQueries({ queryKey: tagKeys.group(slug) }),
        qc.invalidateQueries({ queryKey: commodityKeys.group(slug) }),
      ]),
    detail: (id: string) => qc.invalidateQueries({ queryKey: fileKeys.detail(slug, id) }),
  }
}

export function useUpdateFile(id: string) {
  const qc = useQueryClient()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const detailKey = fileKeys.detail(slug, id)
  return useMutation<FileEntity & { id: string }, Error, UpdateFileRequest>({
    mutationFn: (req) => updateFile(id, req),
    onSuccess: (file) => {
      const cached = qc.getQueryData<{ file: FileEntity & { id: string }; signedUrl?: URLData }>(
        detailKey
      )
      qc.setQueryData(detailKey, {
        file: { ...file, id },
        signedUrl: cached?.signedUrl,
      })
      qc.invalidateQueries({ queryKey: fileKeys.group(slug) })
      qc.invalidateQueries({ queryKey: tagKeys.group(slug) })
      // A new category or link can change which items have a photo.
      qc.invalidateQueries({ queryKey: commodityKeys.group(slug) })
    },
  })
}

// Deleting moves the file to Trash, so the Trash lists and the storage
// breakdown change with it.
export function useDeleteFile() {
  const invalidate = useInvalidate()
  const invalidateTrash = useInvalidateTrash()
  return useMutation<void, Error, string>({
    mutationFn: (id) => deleteFile(id),
    onSuccess: () => Promise.all([invalidate.all(), invalidateTrash()]),
  })
}

export function useBulkDeleteFiles() {
  const invalidate = useInvalidate()
  const invalidateTrash = useInvalidateTrash()
  return useMutation<BulkDeleteResult, Error, string[]>({
    mutationFn: (ids) => bulkDeleteFiles(ids),
    onSuccess: () => Promise.all([invalidate.all(), invalidateTrash()]),
  })
}

interface BulkReclassifyVars {
  ids: string[]
  category: FileCategory
}

export function useBulkReclassifyFiles() {
  const invalidate = useInvalidate()
  return useMutation<BulkDeleteResult, Error, BulkReclassifyVars>({
    mutationFn: ({ ids, category }) => bulkReclassifyFiles(ids, category),
    onSuccess: () => invalidate.all(),
  })
}

interface BulkUpdateFileTagsVars {
  ids: string[]
  change: FileBulkTagsChange
}

// Adds and removes tags on several files. The lists and the tag catalog are
// refetched whatever the outcome, since part of the files may have changed.
export function useBulkUpdateFileTags() {
  const invalidate = useInvalidate()
  return useMutation<FileBulkResult, Error, BulkUpdateFileTagsVars>({
    mutationFn: ({ ids, change }) => bulkUpdateFileTags(ids, change),
    onSettled: () => invalidate.all(),
  })
}

// Per-file upload mutation. Skips the cache-invalidation onSuccess hook
// the other mutations have because the upload dialog runs many uploads
// in a loop and a per-file invalidation would refetch list + counts on
// every iteration. The dialog calls `useInvalidateFiles().all()` once
// after the batch instead.
export function useUploadFile() {
  return useMutation<UploadResult, Error, File>({
    mutationFn: (f) => uploadFile(f),
  })
}

// Public hook so non-mutation callers (like the upload dialog batch)
// can fire a single invalidation when the batch finishes.
export function useInvalidateFiles() {
  return useInvalidate()
}

// Files of the group with the same content as fileId. The upload dialog asks
// right after an upload; the result never changes for a stored file, so it is
// not refetched on focus.
export function useFileDuplicates(
  fileId: string | undefined,
  { enabled = true }: QueryOptions = {}
) {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  return useQuery<ListedFile[]>({
    queryKey: fileKeys.duplicates(slug, fileId ?? ""),
    queryFn: ({ signal }) => {
      if (!fileId) throw new Error("useFileDuplicates called without an id")
      return listFileDuplicates(fileId, signal)
    },
    enabled: enabled && !!fileId,
    staleTime: Infinity,
  })
}

// Attachments change what an entity's Files tab lists and which photo an item
// shows as its cover, so both the files and the commodities caches refresh.
function useInvalidateAttachments() {
  const qc = useQueryClient()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  return () =>
    Promise.all([
      qc.invalidateQueries({ queryKey: fileKeys.group(slug) }),
      qc.invalidateQueries({ queryKey: commodityKeys.group(slug) }),
    ])
}

interface AttachFileVars extends AttachFileRequest {
  fileId: string
}

export function useAttachFile() {
  const invalidate = useInvalidateAttachments()
  return useMutation<FileEntity & { id: string }, Error, AttachFileVars>({
    mutationFn: ({ fileId, ...req }) => attachFile(fileId, req),
    onSuccess: () => invalidate(),
  })
}

interface DetachFileVars {
  fileId: string
  linkId: string
}

export function useDetachFile() {
  const invalidate = useInvalidateAttachments()
  return useMutation<FileEntity & { id: string }, Error, DetachFileVars>({
    mutationFn: ({ fileId, linkId }) => detachFile(fileId, linkId),
    onSuccess: () => invalidate(),
  })
}
