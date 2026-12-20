import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query"

import {
  linkDocumentReference,
  listDocumentReferences,
  removeDocumentReference,
  renameDocumentReference,
} from "./api"
import { documentReferenceKeys } from "./keys"

export function useDocumentReferences(slug: string, itemIds: string[]) {
  return useQuery({
    queryKey: documentReferenceKeys.items(slug, itemIds),
    queryFn: ({ signal }) => listDocumentReferences(slug, itemIds, signal),
    enabled: !!slug && itemIds.length > 0,
  })
}

export function useLinkDocumentReference(slug: string, itemId: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: ({ url, title }: { url: string; title: string }) =>
      linkDocumentReference(slug, itemId, url, title),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: documentReferenceKeys.group(slug) }),
  })
}

export function useRenameDocumentReference(slug: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: ({ id, title }: { id: string; title: string }) =>
      renameDocumentReference(slug, id, title),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: documentReferenceKeys.group(slug) }),
  })
}

export function useRemoveDocumentReference(slug: string, itemId: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: (id: string) => removeDocumentReference(slug, itemId, id),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: documentReferenceKeys.group(slug) }),
  })
}
