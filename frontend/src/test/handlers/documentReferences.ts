import { http, HttpResponse } from "msw"

import type { Schema } from "@/types"

import { apiUrl } from "."

type Reference = Schema<"jsonapi.DocumentReferenceResource">
type LinkedItems = NonNullable<Schema<"jsonapi.DocumentReferencesMeta">["linked_items"]>

export function defaults() {
  return [
    http.get(apiUrl("/g/:groupSlug/document-references"), () => HttpResponse.json({ data: [] })),
  ]
}

export function documentReferenceScenario(
  slug: string,
  initial: Reference[] = [],
  items: LinkedItems = {}
) {
  const root = apiUrl(`/g/${slug}`)
  const path = `${root}/document-references`
  let references = structuredClone(initial)
  return [
    http.get(path, ({ request }) => {
      const ids = new URL(request.url).searchParams.get("commodity_id")?.split(",") ?? []
      return HttpResponse.json({
        data: references.filter((ref) =>
          ref.attributes?.commodity_ids?.some((id) => ids.includes(id))
        ),
        meta: { linked_items: items },
      })
    }),
    http.post(`${path}/preview`, async ({ request }) => {
      const input = (await request.json()) as Schema<"jsonapi.AttachDocumentReferenceRequest">
      const url = input.data?.attributes?.url
      const found = references.find((ref) => ref.attributes?.url === url)
      return HttpResponse.json({
        meta: {
          title: found?.attributes?.title ?? "Paperless-ngx document 117",
          source_name: "Paperless-ngx",
          linked_items: found?.attributes?.commodity_ids?.length ?? 0,
        },
      })
    }),
    http.post(`${root}/commodities/:item/document-references`, async ({ request, params }) => {
      const input = (await request.json()) as Schema<"jsonapi.AttachDocumentReferenceRequest">
      const url = input.data?.attributes?.url
      const found = references.find((ref) => ref.attributes?.url === url)
      if (found?.attributes) {
        found.attributes.commodity_ids = [
          ...new Set([...(found.attributes.commodity_ids ?? []), String(params.item)]),
        ]
        return HttpResponse.json({ data: found })
      }
      const reference: Reference = {
        id: "created-document",
        type: "document_references",
        attributes: {
          url,
          title: input.data?.attributes?.title || "Paperless-ngx document 117",
          source_name: "Paperless-ngx",
          commodity_ids: [String(params.item)],
        },
      }
      references.push(reference)
      return HttpResponse.json({ data: reference }, { status: 201 })
    }),
    http.patch(`${path}/:id`, async ({ request, params }) => {
      const input = (await request.json()) as Schema<"jsonapi.RenameDocumentReferenceRequest">
      const found = references.find((ref) => ref.id === params.id)
      if (!found?.attributes) return new HttpResponse(null, { status: 404 })
      found.attributes.title = input.data?.attributes?.title
      return HttpResponse.json({ data: found })
    }),
    http.delete(`${root}/commodities/:item/document-references/:id`, ({ params }) => {
      const found = references.find((ref) => ref.id === params.id)
      if (!found?.attributes) return new HttpResponse(null, { status: 404 })
      const kept = (found.attributes.commodity_ids ?? []).filter((id) => id !== params.item)
      if (kept.length) found.attributes.commodity_ids = kept
      else references = references.filter((ref) => ref.id !== params.id)
      return new HttpResponse(null, { status: 204 })
    }),
  ]
}
