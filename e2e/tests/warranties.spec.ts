/**
 * E2E coverage for first-class warranty tracking (#1367). Walks the
 * acceptance criterion in the issue:
 *
 *   1. Seed four commodities via the API — one expiring 65 days out
 *      (status=active), one expiring 30 days out (status=expiring),
 *      one expired last week and one expired 120 days ago
 *      (status=expired).
 *   2. Open the dedicated /g/:slug/warranties page → assert each row
 *      lands on the right tab (Covered lists the active and the
 *      expiring row, Expiring soon only the expiring one, Expired only
 *      the one from last week, with a line that counts the older ones
 *      and opens All Items, which lists both).
 *   3. Open one commodity's detail page, click the Warranty tab,
 *      and check the status pill matches the seeded date.
 *
 * The reminder-worker side of the acceptance ("tick clock 35 days
 * → reminder fires once; idempotent on re-run") lives in the Go
 * service unit test
 * `services.TestWarrantyReminderService_RemindOnce_TickClock` —
 * the time-injection logic doesn't translate to Playwright cleanly
 * and the unit test runs deterministically against the same
 * threshold list.
 */
import { expect } from '@playwright/test'

import { test } from '../fixtures/app-fixture.js'
import {
  createCommodityViaAPI,
  deleteCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  resolveActiveGroup,
} from './includes/commodities-api.js'

function dateOffsetISO(daysFromNow: number): string {
  const d = new Date()
  d.setUTCDate(d.getUTCDate() + daysFromNow)
  return d.toISOString().slice(0, 10)
}

test.describe('Warranties — list view + detail surface', () => {
  test('seeded warranties show up under the right tabs and the detail pill matches', async ({
    page,
    request,
  }) => {
    const auth = await extractApiAuth(page)
    const group = await resolveActiveGroup(request, auth)
    const { areaId } = await ensureLocationAndArea(request, auth, group.slug)

    const suffix = `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`
    const seededIDs: string[] = []
    const cleanup = async () => {
      for (const id of seededIDs) {
        await deleteCommodityViaAPI(request, auth, group.slug, id).catch(() => {})
      }
    }

    try {
      const activeName = `Warranty Active ${suffix}`
      const expiringName = `Warranty Expiring ${suffix}`
      const expiredName = `Warranty Expired ${suffix}`
      const olderName = `Warranty Expired Long Ago ${suffix}`

      const { id: activeId } = await createCommodityViaAPI(
        request,
        auth,
        group.slug,
        {
          name: activeName,
          areaId,
          warrantyExpiresAt: dateOffsetISO(65),
        },
        group.groupCurrency,
      )
      seededIDs.push(activeId)

      const { id: expiringId } = await createCommodityViaAPI(
        request,
        auth,
        group.slug,
        {
          name: expiringName,
          areaId,
          warrantyExpiresAt: dateOffsetISO(30),
        },
        group.groupCurrency,
      )
      seededIDs.push(expiringId)

      const { id: expiredId } = await createCommodityViaAPI(
        request,
        auth,
        group.slug,
        {
          name: expiredName,
          areaId,
          warrantyExpiresAt: dateOffsetISO(-7),
        },
        group.groupCurrency,
      )
      seededIDs.push(expiredId)

      const { id: olderId } = await createCommodityViaAPI(
        request,
        auth,
        group.slug,
        {
          name: olderName,
          areaId,
          warrantyExpiresAt: dateOffsetISO(-120),
        },
        group.groupCurrency,
      )
      seededIDs.push(olderId)

      // 1) /warranties default tab is "Expiring" (#1529 polish — the
      //    "all" tab was dropped). Only the expiring row is visible
      //    on first paint; the active + expired rows live behind their
      //    own tabs which the next steps walk.
      //
      // The page reads each tab's count and the open tab's rows with
      // `/commodities?warranty_status=...` requests. On webkit-macos
      // the assertion below sometimes raced the initial fetch and
      // timed out asserting on stale-empty data, so we anchor on a
      // response landing first, and the row check below waits for
      // the row itself.
      const warrantiesResponsePromise = page.waitForResponse(
        (response) =>
          new URL(response.url()).pathname.endsWith('/commodities') &&
          response.request().method() === 'GET' &&
          response.status() === 200,
        { timeout: 30000 },
      )
      await page.goto(`/g/${encodeURIComponent(group.slug)}/warranties`)
      await warrantiesResponsePromise
      await expect(page.getByTestId('page-warranties')).toBeVisible()
      await expect(page.getByTestId('warranties-tab-expiring')).toHaveAttribute(
        'aria-selected',
        'true',
      )
      await expect(page.getByTestId(`warranties-row-${expiringId}`)).toBeVisible({
        timeout: 15000,
      })
      await expect(page.locator(`[data-testid="warranties-row-${activeId}"]`)).toHaveCount(0)
      await expect(page.locator(`[data-testid="warranties-row-${expiredId}"]`)).toHaveCount(0)

      // 2) "Covered" tab — every warranty that covers its item today,
      //    the one ending within 60 days included (#3288).
      await page.getByTestId('warranties-tab-covered').click()
      await expect(page.getByTestId(`warranties-row-${activeId}`)).toBeVisible({ timeout: 15000 })
      await expect(page.getByTestId(`warranties-row-${expiringId}`)).toBeVisible()
      await expect(page.locator(`[data-testid="warranties-row-${expiredId}"]`)).toHaveCount(0)

      // 3) "Expired" tab — hits warranty_status=expired with
      //    warranty_expires_from 90 days back, so the warranty that
      //    ended 120 days ago is left out and counted on the line at
      //    the end of the tab. The group's seed data may hold older
      //    expired warranties too, so the count is not pinned.
      await page.getByTestId('warranties-tab-expired').click()
      await expect(page.getByTestId(`warranties-row-${expiredId}`)).toBeVisible({ timeout: 15000 })
      await expect(page.locator(`[data-testid="warranties-row-${activeId}"]`)).toHaveCount(0)
      await expect(page.locator(`[data-testid="warranties-row-${expiringId}"]`)).toHaveCount(0)
      await expect(page.locator(`[data-testid="warranties-row-${olderId}"]`)).toHaveCount(0)
      const older = page.getByTestId('warranties-expired-older')
      await expect(older).toContainText(/\d+ more warrant(y|ies) expired more than 90 days ago\./)
      const allExpired = older.getByRole('link', { name: 'See all expired warranties in All Items' })
      await expect(allExpired).toHaveAttribute(
        'href',
        `/g/${encodeURIComponent(group.slug)}/commodities?warranty=expired`,
      )
      // All Items lists every expired warranty, the recent one included.
      await allExpired.click()
      await expect(page).toHaveURL(/\/commodities\?warranty=expired$/)
      await expect(page.getByText(olderName, { exact: true }).first()).toBeVisible({
        timeout: 15000,
      })
      await expect(page.getByText(expiredName, { exact: true }).first()).toBeVisible()
      await expect(page.getByText(activeName, { exact: true })).toHaveCount(0)

      // 4) Detail page — Warranty tab shows the computed pill. Use the
      //    new `?tab=warranty` deep-link path (#1545) so we exercise
      //    that surface end-to-end as well.
      await page.goto(
        `/g/${encodeURIComponent(group.slug)}/commodities/${encodeURIComponent(expiringId)}?tab=warranty`,
      )
      await expect(page.getByTestId('commodity-detail-warranty')).toBeVisible()
      await expect(page.getByTestId('commodity-detail-warranty-status')).toContainText(
        /Expiring soon/i,
      )
    } finally {
      await cleanup()
    }
  })
})
