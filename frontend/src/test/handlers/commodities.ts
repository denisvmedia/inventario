import { http, HttpResponse } from "msw"

import { apiUrl } from "."

// CoverFixture mirrors the `meta.covers[id]` payload the BE attaches to
// commodity list responses (issue #1451 option A — first photo). Pass a
// map `{commodityId: cover}` to `list()` to opt in; absent ids render
// the type-icon fallback, same as the real handler.
export interface CoverFixture {
  file_id: string
  thumbnails: Record<string, string>
  source?: "first_photo" | "explicit"
}

// Backend mounts commodity routes inside /g/{slug}/commodities. Tests pass
// the slug they expect to see in the URL so MSW exact-matches the
// http-client rewrite output.
export function list(slug: string, items: unknown[] = [], covers?: Record<string, CoverFixture>) {
  return [
    http.get(apiUrl(`/g/${encodeURIComponent(slug)}/commodities`), () => {
      const body: Record<string, unknown> = { data: items }
      if (covers && Object.keys(covers).length > 0) {
        body.meta = { covers }
      }
      return HttpResponse.json(body)
    }),
  ]
}

// ListFixture is one entry of listByQuery. With count above 1 it stands for
// that many items that share its attributes, numbered from 1 in their id and
// name ("<id>-7", "<name> 7"), so a test can describe a group of any size
// without building every row.
export interface ListFixture {
  id: string
  attributes: Record<string, unknown>
  count?: number
  // The item's photo, returned under meta.covers for each of its rows.
  cover?: CoverFixture
}

// The days a warranty counts as ending soon (models.WarrantyExpiringWindowDays).
const WARRANTY_EXPIRING_DAYS = 60

// The warranty bucket the server's warranty_status filter puts an end date
// in: it compares YYYY-MM-DD strings with today and today + 60 days in UTC.
function serverWarrantyStatus(date: unknown, now: Date): string {
  if (typeof date !== "string" || date === "") return "none"
  const day = (offset: number) =>
    new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + offset))
      .toISOString()
      .slice(0, 10)
  if (date < day(0)) return "expired"
  if (date <= day(WARRANTY_EXPIRING_DAYS)) return "expiring"
  return "active"
}

// listByQuery answers GET /commodities as the server does for the parameters
// below, and ignores the others. include_inactive=false keeps the items in
// use that are not drafts; warranty_status (repeatable, OR-ed) keeps the
// items in those warranty buckets; warranty_expires_before keeps the items
// whose warranty ends before that day and warranty_expires_from those whose
// warranty ends on that day or later; sort=[-]warranty_expires_at orders by end
// date with items without one last in both directions, sort=[-]name by name
// ignoring case, ties by id in the same direction; page and per_page (1 to
// 100, else 50) cut the page; meta.commodities is the number of items the
// filters select. Without sort the fixtures keep the order given, which
// stands for the server's default name order. The items of one fixture keep
// their numbering in either direction. onRequest sees each query string.
export function listByQuery(
  slug: string,
  fixtures: ListFixture[],
  onRequest?: (params: URLSearchParams) => void
) {
  return [
    http.get(apiUrl(`/g/${encodeURIComponent(slug)}/commodities`), ({ request }) => {
      const params = new URL(request.url).searchParams
      onRequest?.(params)
      const now = new Date()
      const listedOnly = params.get("include_inactive") === "false"
      const statuses = params.getAll("warranty_status")
      const before = params.get("warranty_expires_before")
      const from = params.get("warranty_expires_from")
      let matching = fixtures.filter((f) => {
        const a = f.attributes
        if (listedOnly && (a.draft === true || (a.status ?? "in_use") !== "in_use")) return false
        const ends = typeof a.warranty_expires_at === "string" ? a.warranty_expires_at : ""
        if (before && (ends === "" || ends >= before)) return false
        if (from && (ends === "" || ends < from)) return false
        return (
          statuses.length === 0 ||
          statuses.includes(serverWarrantyStatus(a.warranty_expires_at, now))
        )
      })
      const sort = params.get("sort")
      if (sort) {
        const desc = sort.startsWith("-")
        const field = desc ? sort.slice(1) : sort
        const dir = desc ? -1 : 1
        const key = (f: ListFixture): string | null => {
          const v = f.attributes[field]
          if (typeof v !== "string" || v === "") return null
          return field === "name" ? v.toLowerCase() : v
        }
        const cmp = (x: string, y: string) => (x < y ? -1 : x > y ? 1 : 0)
        matching = [...matching].sort((a, b) => {
          const ka = key(a)
          const kb = key(b)
          if (ka === kb) return dir * cmp(a.id, b.id)
          if (ka === null) return 1
          if (kb === null) return -1
          return dir * cmp(ka, kb)
        })
      }
      const page = Math.max(1, Number(params.get("page") ?? "1") || 1)
      const asked = Number(params.get("per_page") ?? "50")
      const perPage = Number.isInteger(asked) && asked >= 1 && asked <= 100 ? asked : 50
      const total = matching.reduce((n, f) => n + (f.count ?? 1), 0)
      const data: unknown[] = []
      const covers: Record<string, CoverFixture> = {}
      let skip = (page - 1) * perPage
      for (const f of matching) {
        if (data.length >= perPage) break
        const count = f.count ?? 1
        if (skip >= count) {
          skip -= count
          continue
        }
        for (let i = skip; i < count && data.length < perPage; i++) {
          const id = count === 1 ? f.id : `${f.id}-${i + 1}`
          const name = count === 1 ? f.attributes.name : `${String(f.attributes.name)} ${i + 1}`
          data.push({ id, type: "commodities", attributes: { ...f.attributes, id, name } })
          if (f.cover) covers[id] = f.cover
        }
        skip = 0
      }
      return HttpResponse.json({
        data,
        meta: { commodities: total, ...(Object.keys(covers).length > 0 ? { covers } : {}) },
      })
    }),
  ]
}

// tagCounts backs GET /commodities/tag-counts. onRequest sees the query
// string, for tests that check which filters reach the counts.
export function tagCounts(
  slug: string,
  data: { tags: Record<string, number>; untagged: number },
  onRequest?: (params: URLSearchParams) => void
) {
  return [
    http.get(apiUrl(`/g/${encodeURIComponent(slug)}/commodities/tag-counts`), ({ request }) => {
      onRequest?.(new URL(request.url).searchParams)
      return HttpResponse.json({ data })
    }),
  ]
}

// counts backs GET /commodities/counts, the item counts per type and per
// warranty status the server takes over the whole group. A status left out
// counts 0. onRequest sees each request.
export function counts(
  slug: string,
  data: {
    types?: Record<string, number>
    warrantyStatuses?: Partial<Record<"active" | "expiring" | "expired" | "none", number>>
  } = {},
  onRequest?: () => void
) {
  return [
    http.get(apiUrl(`/g/${encodeURIComponent(slug)}/commodities/counts`), () => {
      onRequest?.()
      return HttpResponse.json({
        data: {
          types: data.types ?? {},
          warranty_statuses: {
            active: 0,
            expiring: 0,
            expired: 0,
            none: 0,
            ...data.warrantyStatuses,
          },
        },
      })
    }),
  ]
}

export function countsError(slug: string, status = 500) {
  return [
    http.get(apiUrl(`/g/${encodeURIComponent(slug)}/commodities/counts`), () =>
      HttpResponse.json({ error: "boom" }, { status })
    ),
  ]
}

// brands backs GET /commodities/brands: it returns the fixture brands that
// contain the q parameter, ignoring case, up to the limit parameter.
export function brands(slug: string, data: { brand: string; count: number }[]) {
  return [
    http.get(apiUrl(`/g/${encodeURIComponent(slug)}/commodities/brands`), ({ request }) => {
      const params = new URL(request.url).searchParams
      const q = (params.get("q") ?? "").toLowerCase()
      const limit = Number(params.get("limit") ?? "20")
      const matching = data.filter((b) => b.brand.toLowerCase().includes(q)).slice(0, limit)
      return HttpResponse.json({ data: matching })
    }),
  ]
}

export function detail(slug: string, id: string, item: unknown, cover?: CoverFixture) {
  return [
    http.get(apiUrl(`/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(id)}`), () => {
      const body: Record<string, unknown> = { data: item }
      if (cover) {
        body.meta = { cover }
      }
      return HttpResponse.json(body)
    }),
  ]
}

export function error(slug: string, status = 500) {
  return [
    http.get(apiUrl(`/g/${encodeURIComponent(slug)}/commodities`), () =>
      HttpResponse.json({ error: "boom" }, { status })
    ),
  ]
}

// Mocks /commodities/values — the dashboard's "Estimated total value"
// card and the area-detail Est. value stat hit this endpoint. The
// shape mirrors `jsonapi.ValueResponse` + `jsonapi.NamedTotal` from
// the OpenAPI codegen: per-location/area entries carry `{id, name,
// value}` (NOT `total`; the BE renamed in #1632 to align FE with the
// generated schema). The legacy `{name, total}` aliases are still
// accepted by this factory so older Dashboard tests don't have to
// rename in lockstep.
export interface NamedTotalFixture {
  id?: string
  name: string
  value?: number
  unvaluedCount?: number
  // Defaults to 1 when the value is nonzero, as for the global total.
  valuedCount?: number
  draftCount?: number
  inactiveCount?: number
  /** @deprecated alias for `value` — kept for back-compat with pre-#1632 tests. */
  total?: number
}

export function values(
  slug: string,
  attrs: {
    globalTotal?: number
    valuedCount?: number
    unvaluedCount?: number
    draftCount?: number
    inactiveCount?: number
    locationTotals?: NamedTotalFixture[]
    areaTotals?: NamedTotalFixture[]
  } = {}
) {
  const toEntry = (t: NamedTotalFixture) => {
    const value = t.value ?? t.total ?? 0
    return {
      id: t.id ?? "",
      name: t.name,
      value,
      unvalued_count: t.unvaluedCount ?? 0,
      valued_count: t.valuedCount ?? (value ? 1 : 0),
      draft_count: t.draftCount ?? 0,
      inactive_count: t.inactiveCount ?? 0,
    }
  }
  return [
    http.get(apiUrl(`/g/${encodeURIComponent(slug)}/commodities/values`), () =>
      HttpResponse.json({
        data: {
          id: "value",
          type: "values",
          attributes: {
            global_total: attrs.globalTotal ?? 0,
            // A total with no count behind it would read as "no known
            // value"; older fixtures that give only a nonzero total mean
            // one valued item.
            valued_count: attrs.valuedCount ?? (attrs.globalTotal ? 1 : 0),
            unvalued_count: attrs.unvaluedCount ?? 0,
            draft_count: attrs.draftCount ?? 0,
            inactive_count: attrs.inactiveCount ?? 0,
            location_totals: (attrs.locationTotals ?? []).map(toEntry),
            area_totals: (attrs.areaTotals ?? []).map(toEntry),
          },
        },
      })
    ),
  ]
}

export function valuesError(slug: string, status = 500) {
  return [
    http.get(apiUrl(`/g/${encodeURIComponent(slug)}/commodities/values`), () =>
      HttpResponse.json({ error: "boom" }, { status })
    ),
  ]
}

// CRUD + bulk handlers used by the items page (#1410). Each returns
// the JSON:API envelope the real handler would produce; tests don't
// need to assert the request body (MSW lets them check via `.use()`).
export function create(slug: string, response: unknown) {
  return [
    http.post(apiUrl(`/g/${encodeURIComponent(slug)}/commodities`), () =>
      HttpResponse.json({ data: response }, { status: 201 })
    ),
  ]
}

export function update(slug: string, id: string, response: unknown) {
  return [
    http.put(apiUrl(`/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(id)}`), () =>
      HttpResponse.json({ data: response })
    ),
  ]
}

export function remove(slug: string, id: string) {
  return [
    http.delete(
      apiUrl(`/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(id)}`),
      () => new HttpResponse(null, { status: 204 })
    ),
  ]
}

// The bulk handlers answer like the server does when every id succeeds.
// onRequest sees the request attributes; respond overrides the response, for
// partial results and errors.
type BulkAttributes = Record<string, unknown> & { ids?: string[] }
interface BulkHandlerOptions {
  onRequest?: (attributes: BulkAttributes) => void
  respond?: (attributes: BulkAttributes) => Response | Promise<Response>
}

export function bulkResultResponse(result: {
  succeeded?: string[]
  skipped?: { id: string; name?: string }[]
  failed?: {
    id: string
    name?: string
    code?: string
    error?: string
    field?: string
    reason?: string
  }[]
  notes?: { id: string; name?: string; code: string }[]
}) {
  return HttpResponse.json({
    data: {
      id: "bulk-result",
      type: "commodities.bulk_result",
      attributes: {
        succeeded: result.succeeded ?? [],
        failed: result.failed ?? [],
        ...(result.skipped ? { skipped: result.skipped } : {}),
        ...(result.notes ? { notes: result.notes } : {}),
      },
    },
  })
}

function bulkHandler(slug: string, action: string, opts: BulkHandlerOptions) {
  return [
    http.post(
      apiUrl(`/g/${encodeURIComponent(slug)}/commodities/${action}`),
      async ({ request }) => {
        const body = (await request.json()) as { data?: { attributes?: BulkAttributes } }
        const attributes = body.data?.attributes ?? {}
        opts.onRequest?.(attributes)
        if (opts.respond) return opts.respond(attributes)
        return bulkResultResponse({ succeeded: attributes.ids ?? [] })
      }
    ),
  ]
}

export function bulkDelete(slug: string, opts: BulkHandlerOptions = {}) {
  return bulkHandler(slug, "bulk-delete", opts)
}

export function bulkMove(slug: string, opts: BulkHandlerOptions = {}) {
  return bulkHandler(slug, "bulk-move", opts)
}

export function bulkUpdate(slug: string, opts: BulkHandlerOptions = {}) {
  return bulkHandler(slug, "bulk-update", opts)
}

// CommodityEventFixture mirrors the BE list-row shape returned by
// GET /commodities/{id}/events (issue #1450). Pass an array to `events()`
// to opt in; absent calls 200 with no rows.
export interface CommodityEventFixture {
  id: string
  type?: "commodity_events"
  commodity_id?: string
  kind: string
  occurred_at: string
  before?: Record<string, unknown>
  after?: Record<string, unknown>
  note?: string
  meta?: { actor?: { id: string; name?: string; email?: string } }
}

// Mocks /commodities/{id}/events. The handler returns the rows passed
// in; the FE timeline renders newest-first so callers should already
// pass them in that order (the BE does the same).
export function events(slug: string, id: string, rows: CommodityEventFixture[] = []) {
  return [
    http.get(
      apiUrl(`/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(id)}/events`),
      () =>
        HttpResponse.json({
          data: rows.map((r) => ({
            type: "commodity_events",
            commodity_id: id,
            ...r,
          })),
          meta: { events: rows.length, total: rows.length },
        })
    ),
  ]
}
