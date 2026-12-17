/**
 * API-level helpers for commodity / location / area seeding in e2e
 * specs. Pairs with the UI-driven `commodities.ts` helpers — those
 * exercise the multi-step Add-Item dialog (which is what you want when
 * the dialog itself is the unit under test); these drive the BE
 * directly so bulk / filter / sort / search specs can seed two-dozen
 * commodities cheaply without repeatedly walking the wizard.
 *
 * Auth is captured from the page's `localStorage` / `sessionStorage`
 * after the canonical `app-fixture.ts` log-in, so the helpers run as
 * the authenticated user the spec was given. CSRF is required for any
 * write — the BE rejects mutations without it.
 */

import { expect, type Page, type APIRequestContext } from '@playwright/test'

export interface ApiAuth {
  accessToken: string
  csrfToken: string
}

/**
 * Read the auth pair set by the React app after a successful login.
 * Throws when either piece is missing — that's a sign the spec didn't
 * use the `app-fixture.ts` page (or that the storage shape changed).
 */
export async function extractApiAuth(page: Page): Promise<ApiAuth> {
  const accessToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '')
  const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '')
  if (!accessToken) {
    throw new Error(
      'extractApiAuth: no `inventario_token` in localStorage — was the page authenticated via app-fixture.ts?',
    )
  }
  if (!csrfToken) {
    throw new Error(
      'extractApiAuth: no `inventario_csrf_token` in sessionStorage — login completed but CSRF mint missed',
    )
  }
  return { accessToken, csrfToken }
}

export function authHeaders(auth: ApiAuth): Record<string, string> {
  return {
    'Content-Type': 'application/vnd.api+json',
    Accept: 'application/vnd.api+json',
    Authorization: `Bearer ${auth.accessToken}`,
    'X-CSRF-Token': auth.csrfToken,
  }
}

/**
 * Resolve the active group's slug + group currency. The React http
 * client rewrites `/api/v1/...` to `/api/v1/g/{slug}/...` per request;
 * Playwright's request fixture skips that wrapping, so callers need
 * the slug explicitly to build the right URL.
 */
export interface ResolvedGroup {
  id: string
  slug: string
  groupCurrency: string
}

export async function resolveActiveGroup(
  request: APIRequestContext,
  auth: ApiAuth,
): Promise<ResolvedGroup> {
  const resp = await request.get('/api/v1/groups', { headers: authHeaders(auth) })
  if (!resp.ok()) {
    throw new Error(`resolveActiveGroup: GET /groups → ${resp.status()} ${await resp.text()}`)
  }
  const body = (await resp.json()) as {
    data?: Array<{ id: string; attributes: { slug?: string; group_currency?: string } }>
  }
  const group = body.data?.[0]
  if (!group?.attributes?.slug) {
    throw new Error('resolveActiveGroup: user has no usable group slug')
  }
  return {
    id: group.id,
    slug: group.attributes.slug,
    groupCurrency: group.attributes.group_currency ?? 'USD',
  }
}

/**
 * Find the first existing location/area pair in the active group, or
 * create one if the group is empty. The bulk / filter specs don't
 * care about the location/area names — they just need a target for
 * `area_id` on the commodities they seed.
 */
export async function ensureLocationAndArea(
  request: APIRequestContext,
  auth: ApiAuth,
  slug: string,
): Promise<{ locationId: string; areaId: string }> {
  const apiBase = `/api/v1/g/${encodeURIComponent(slug)}`
  const headers = authHeaders(auth)

  // Locations
  const locationsResp = await request.get(`${apiBase}/locations`, { headers })
  if (!locationsResp.ok()) {
    throw new Error(
      `ensureLocationAndArea: GET /locations → ${locationsResp.status()} ${await locationsResp.text()}`,
    )
  }
  const locationsBody = (await locationsResp.json()) as { data?: Array<{ id: string }> }
  let locationId: string
  if (locationsBody.data && locationsBody.data.length > 0) {
    locationId = locationsBody.data[0].id
  } else {
    const created = await request.post(`${apiBase}/locations`, {
      headers,
      data: {
        data: {
          type: 'locations',
          attributes: { name: 'API helper location', address: 'API helper address' },
        },
      },
    })
    if (!created.ok()) {
      throw new Error(
        `ensureLocationAndArea: POST /locations → ${created.status()} ${await created.text()}`,
      )
    }
    locationId = (await created.json()).data.id
  }

  // Areas (flat list, location_id on each row)
  const areasResp = await request.get(`${apiBase}/areas`, { headers })
  if (!areasResp.ok()) {
    throw new Error(
      `ensureLocationAndArea: GET /areas → ${areasResp.status()} ${await areasResp.text()}`,
    )
  }
  const areasBody = (await areasResp.json()) as { data?: Array<{ id: string }> }
  let areaId: string
  if (areasBody.data && areasBody.data.length > 0) {
    areaId = areasBody.data[0].id
  } else {
    const created = await request.post(`${apiBase}/areas`, {
      headers,
      data: {
        data: {
          type: 'areas',
          attributes: { name: 'API helper area', location_id: locationId },
        },
      },
    })
    if (!created.ok()) {
      throw new Error(
        `ensureLocationAndArea: POST /areas → ${created.status()} ${await created.text()}`,
      )
    }
    areaId = (await created.json()).data.id
  }

  return { locationId, areaId }
}

export interface CreateCommodityParams {
  name: string
  shortName?: string
  type?: string
  status?: 'in_use' | 'sold' | 'lost' | 'disposed' | 'written_off' | 'donated' | 'stolen'
  areaId: string
  count?: number
  originalPrice?: number
  /** The current value in the group currency. Defaults to the original
   *  price, or unknown without one. */
  currentPrice?: number | null
  /** ISO-4217. Defaults to the group currency. */
  currency?: string
  draft?: boolean
  /**
   * ISO `YYYY-MM-DD`. The BE schema is `TEXT` and is NOT auto-filled
   * server-side, so sequential creates without an explicit value all
   * end up with the same (empty) `registered_date` and the
   * `sort=-registered_date` ordering becomes undefined. Pass distinct
   * values when the spec asserts on date-ordered output.
   */
  registeredDate?: string
  /** ISO `YYYY-MM-DD`. Sets `warranty_expires_at` (#1367). When
   *  omitted, the row ships without a tracked warranty. */
  warrantyExpiresAt?: string
  /** Free-form warranty notes (#1367). */
  warrantyNotes?: string
  serialNumber?: string
  extraSerialNumbers?: string[]
  partNumbers?: string[]
  /** Tag texts; the server creates missing tags with the text as label. */
  tags?: string[]
  comments?: string
  brand?: string
  model?: string
  /** The id of a seller of the group (#2804). */
  sellerId?: string
}

/**
 * POST /commodities with the same JSON:API envelope the
 * CommodityFormDialog submits. Returns the new commodity's id.
 *
 * Defaults: count=1, status=in_use, type=other, originalPrice=0 (a
 * known zero), currency = group currency. The current value is the
 * original price when one is given and unknown otherwise, since a
 * current value of 0 is a known zero that would stand in for the item's
 * value. The converted price is left out (unknown): it does not apply
 * when the purchase currency is the group currency.
 */
export async function createCommodityViaAPI(
  request: APIRequestContext,
  auth: ApiAuth,
  slug: string,
  params: CreateCommodityParams,
  groupCurrency = 'USD',
): Promise<{ id: string; name: string }> {
  const currency = params.currency ?? groupCurrency
  const attributes: Record<string, unknown> = {
    name: params.name,
    short_name: params.shortName ?? params.name.slice(-20),
    type: params.type ?? 'other',
    status: params.status ?? 'in_use',
    area_id: params.areaId,
    count: params.count ?? 1,
    purchase_date: '2026-01-01',
    original_price: params.originalPrice ?? 0,
    original_price_currency: currency,
    current_price:
      params.currentPrice !== undefined ? params.currentPrice : (params.originalPrice ?? null),
    draft: params.draft ?? false,
  }
  if (params.registeredDate) {
    attributes.registered_date = params.registeredDate
  }
  if (params.warrantyExpiresAt) {
    attributes.warranty_expires_at = params.warrantyExpiresAt
  }
  if (params.warrantyNotes) {
    attributes.warranty_notes = params.warrantyNotes
  }
  if (params.serialNumber) attributes.serial_number = params.serialNumber
  if (params.extraSerialNumbers) attributes.extra_serial_numbers = params.extraSerialNumbers
  if (params.partNumbers) attributes.part_numbers = params.partNumbers
  if (params.tags) attributes.tags = params.tags
  if (params.comments) attributes.comments = params.comments
  if (params.brand) attributes.brand = params.brand
  if (params.model) attributes.model = params.model
  if (params.sellerId) attributes.seller_id = params.sellerId
  const resp = await request.post(`/api/v1/g/${encodeURIComponent(slug)}/commodities`, {
    headers: authHeaders(auth),
    data: {
      data: {
        type: 'commodities',
        attributes,
      },
    },
  })
  if (!resp.ok()) {
    throw new Error(
      `createCommodityViaAPI: POST /commodities → ${resp.status()} ${await resp.text()}`,
    )
  }
  const body = await resp.json()
  expect(body?.data?.id, 'createCommodityViaAPI: response missing data.id').toBeTruthy()
  return { id: body.data.id as string, name: params.name }
}

/**
 * GET a live commodity's attributes by id.
 */
export async function getCommodityViaAPI(
  request: APIRequestContext,
  auth: ApiAuth,
  slug: string,
  id: string,
): Promise<Record<string, unknown>> {
  const resp = await request.get(
    `/api/v1/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(id)}`,
    { headers: authHeaders(auth) },
  )
  if (!resp.ok()) {
    throw new Error(`getCommodityViaAPI: GET /commodities/${id} → ${resp.status()} ${await resp.text()}`)
  }
  const body = await resp.json()
  return (body?.data?.attributes ?? {}) as Record<string, unknown>
}

/**
 * DELETE a commodity by id. Best-effort cleanup — silent on 404 so
 * test teardown doesn't blow up if a previous step already removed
 * the row.
 */
export async function deleteCommodityViaAPI(
  request: APIRequestContext,
  auth: ApiAuth,
  slug: string,
  id: string,
): Promise<void> {
  const resp = await request.delete(
    `/api/v1/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(id)}`,
    { headers: authHeaders(auth) },
  )
  if (resp.status() === 404) return
  if (!resp.ok() && resp.status() !== 204) {
    throw new Error(
      `deleteCommodityViaAPI: DELETE /commodities/${id} → ${resp.status()} ${await resp.text()}`,
    )
  }
}

/**
 * DELETE a commodity from the trash for good. Silent on 404 so cleanup
 * can run whether or not the commodity reached the trash.
 */
export async function purgeTrashedCommodityViaAPI(
  request: APIRequestContext,
  auth: ApiAuth,
  slug: string,
  id: string,
): Promise<void> {
  const resp = await request.delete(
    `/api/v1/g/${encodeURIComponent(slug)}/trash/commodities/${encodeURIComponent(id)}`,
    { headers: authHeaders(auth) },
  )
  if (resp.status() === 404) return
  if (!resp.ok() && resp.status() !== 204) {
    throw new Error(
      `purgeTrashedCommodityViaAPI: DELETE /trash/commodities/${id} → ${resp.status()} ${await resp.text()}`,
    )
  }
}

/**
 * DELETE every item tag of the group whose label or slug contains text.
 * Deleting an item keeps the tags it carried, so a spec that creates tags
 * removes them with this; otherwise they pile up in the shared e2e group
 * across specs and retries. Silent on 404, like the item cleanup.
 */
export async function deleteCommodityTagsViaAPI(
  request: APIRequestContext,
  auth: ApiAuth,
  slug: string,
  text: string,
): Promise<void> {
  const base = `/api/v1/g/${encodeURIComponent(slug)}/tags`
  const list = await request.get(
    `${base}?kind=commodity&per_page=100&q=${encodeURIComponent(text)}`,
    { headers: authHeaders(auth) },
  )
  if (!list.ok()) {
    throw new Error(`deleteCommodityTagsViaAPI: GET /tags → ${list.status()} ${await list.text()}`)
  }
  const body = (await list.json()) as { data?: Array<{ id: string }> }
  for (const tag of body.data ?? []) {
    const resp = await request.delete(`${base}/${encodeURIComponent(tag.id)}`, {
      headers: authHeaders(auth),
    })
    if (!resp.ok() && resp.status() !== 404) {
      throw new Error(
        `deleteCommodityTagsViaAPI: DELETE /tags/${tag.id} → ${resp.status()} ${await resp.text()}`,
      )
    }
  }
}

/**
 * POST /areas. Used by bulk-move tests that need a second area on the
 * same location to move commodities into. Mirrors the AreaFormDialog
 * envelope (jsonapi/areas.go binds `AreaRequest`).
 */
export async function createAreaViaAPI(
  request: APIRequestContext,
  auth: ApiAuth,
  slug: string,
  locationId: string,
  name: string,
): Promise<{ id: string; name: string }> {
  const resp = await request.post(`/api/v1/g/${encodeURIComponent(slug)}/areas`, {
    headers: authHeaders(auth),
    data: {
      data: {
        type: 'areas',
        attributes: { name, location_id: locationId },
      },
    },
  })
  if (!resp.ok()) {
    throw new Error(`createAreaViaAPI: POST /areas → ${resp.status()} ${await resp.text()}`)
  }
  const body = await resp.json()
  expect(body?.data?.id, 'createAreaViaAPI: response missing data.id').toBeTruthy()
  return { id: body.data.id as string, name }
}

/**
 * DELETE an area by id. Best-effort cleanup — silent on 404. Note
 * that the BE rejects DELETE on areas that still own commodities
 * (422), so callers must clear out the commodities first.
 */
export async function deleteAreaViaAPI(
  request: APIRequestContext,
  auth: ApiAuth,
  slug: string,
  id: string,
): Promise<void> {
  const resp = await request.delete(
    `/api/v1/g/${encodeURIComponent(slug)}/areas/${encodeURIComponent(id)}`,
    { headers: authHeaders(auth) },
  )
  if (resp.status() === 404) return
  if (!resp.ok() && resp.status() !== 204) {
    throw new Error(
      `deleteAreaViaAPI: DELETE /areas/${id} → ${resp.status()} ${await resp.text()}`,
    )
  }
}
