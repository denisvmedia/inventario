import { http, HttpResponse } from "msw"

import type { ItemRefPayload } from "@/features/commodities/api"

import { apiUrl } from "."
import { rowsWithCovers } from "./covers"

// ServiceAttrs mirrors models.CommodityService — `commodity_id`,
// `provider_*`, `reason`, dates, optional cost pair, `returned_at`
// (nullable while open).
type ServiceAttrs = {
  id: string
  commodity_id: string
  provider_name: string
  provider_contact?: string
  reason?: string
  sent_at: string
  expected_return_at?: string | null
  returned_at?: string | null
  cost_amount?: string
  cost_currency?: string
}

type ServiceWithCommodity = ServiceAttrs & {
  commodity?: ItemRefPayload
}

export function listForCommodity(slug: string, commodityID: string, items: ServiceAttrs[] = []) {
  return [
    http.get(
      apiUrl(
        `/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(commodityID)}/services`
      ),
      () =>
        HttpResponse.json({
          data: items,
          meta: { services: items.length, total: items.length },
        })
    ),
  ]
}

export function listGroup(slug: string, items: ServiceWithCommodity[] = []) {
  return [
    http.get(apiUrl(`/g/${encodeURIComponent(slug)}/services`), ({ request }) => {
      const params = new URL(request.url).searchParams
      const state = params.get("state")
      const today = new Date().toISOString().slice(0, 10)
      const records = items.filter((row) => {
        if (state === "completed") return !!row.returned_at
        if (state === "open") return !row.returned_at
        if (state === "overdue")
          return !row.returned_at && !!row.expected_return_at && row.expected_return_at < today
        return true
      })
      const perPage = Math.min(Number(params.get("per_page")) || 50, 100)
      const start = (Math.max(Number(params.get("page")) || 1, 1) - 1) * perPage
      const paged = records.slice(start, start + perPage)
      return HttpResponse.json({
        data: rowsWithCovers(params, paged),
        meta: { services: paged.length, total: records.length },
      })
    }),
  ]
}

export function counts(slug: string, byCommodity: Record<string, number> = {}) {
  return [
    http.get(apiUrl(`/g/${encodeURIComponent(slug)}/services/counts`), () =>
      HttpResponse.json({ data: byCommodity })
    ),
  ]
}

// Single-service responses use the canonical `{data: {id, type,
// attributes}}` envelope (#1510 bugfix; matches CommodityResponse and
// post-#1510 CommodityLoanResponse).
export function startService(slug: string, commodityID: string, response: ServiceAttrs) {
  return [
    http.post(
      apiUrl(
        `/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(commodityID)}/services`
      ),
      () =>
        HttpResponse.json(
          { data: { id: response.id, type: "commodity_services", attributes: response } },
          { status: 201 }
        )
    ),
  ]
}

export function returnService(
  slug: string,
  commodityID: string,
  serviceID: string,
  response: ServiceAttrs
) {
  return [
    http.post(
      apiUrl(
        `/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(commodityID)}/services/${encodeURIComponent(serviceID)}/return`
      ),
      () =>
        HttpResponse.json({
          data: { id: response.id, type: "commodity_services", attributes: response },
        })
    ),
  ]
}

export function deleteService(slug: string, commodityID: string, serviceID: string) {
  return [
    http.delete(
      apiUrl(
        `/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(commodityID)}/services/${encodeURIComponent(serviceID)}`
      ),
      () => new HttpResponse(null, { status: 204 })
    ),
  ]
}
