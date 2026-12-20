import { http } from "@/lib/http"
import type { Schema } from "@/types"

export type DocumentReference = Schema<"jsonapi.DocumentReferenceAttributes"> & { id: string }
type ReferenceView = Schema<"jsonapi.DocumentReferenceResource">

export type DocumentReferencePreview = Schema<"jsonapi.DocumentReferencePreview">
export type LinkedItemSummary = Schema<"jsonapi.LinkedItemSummary">

export async function listDocumentReferences(
  slug: string,
  itemIds: string[],
  signal?: AbortSignal
) {
  const search = new URLSearchParams({ commodity_id: itemIds.join(",") })
  const response = await http.get<Schema<"jsonapi.DocumentReferencesResponse">>(
    groupPath(slug, `/document-references?${search}`),
    { signal }
  )
  return {
    references: (response.data ?? []).map(toReference),
    linkedItems: response.meta?.linked_items ?? {},
  }
}

export async function previewDocumentReference(slug: string, url: string, signal: AbortSignal) {
  const response = await http.post<Schema<"jsonapi.DocumentReferencePreviewResponse">>(
    groupPath(slug, "/document-references/preview"),
    { data: { type: "document_references", attributes: { url } } },
    { signal }
  )
  return response.meta
}

export async function linkDocumentReference(
  slug: string,
  itemId: string,
  url: string,
  title: string
) {
  const response = await http.post<Schema<"jsonapi.DocumentReferenceResponse">>(
    itemPath(slug, itemId),
    {
      data: { type: "document_references", attributes: { url, title } },
    }
  )
  return toReference(response.data)
}

export async function renameDocumentReference(slug: string, id: string, title: string) {
  await http.patch(groupPath(slug, `/document-references/${encodeURIComponent(id)}`), {
    data: { id, type: "document_references", attributes: { title } },
  })
}

export async function removeDocumentReference(slug: string, itemId: string, id: string) {
  await http.del(`${itemPath(slug, itemId)}/${encodeURIComponent(id)}`)
}

function itemPath(slug: string, itemId: string) {
  return groupPath(slug, `/commodities/${encodeURIComponent(itemId)}/document-references`)
}

function groupPath(slug: string, path: string) {
  return `/g/${encodeURIComponent(slug)}${path}`
}

function toReference(resource: ReferenceView | undefined): DocumentReference {
  if (!resource?.id || !resource.attributes) throw new Error("Missing document reference")
  return { ...resource.attributes, id: resource.id }
}
