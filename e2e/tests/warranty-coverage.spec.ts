/**
 * "What is covered today?" means the same on Reports & Analytics, the
 * Warranties page and the profile (#3288). A warranty that ends today, or
 * within 60 days, still covers its item, so it counts as covered and as
 * ending soon; the warranty health chart keeps disjoint ranges so no item
 * counts twice.
 *
 * The spec works in a throwaway group so the counts are exact.
 */
import { expect } from '@playwright/test'

import { test } from '../fixtures/app-fixture.js'
import {
  createCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
} from './includes/commodities-api.js'
import { createGroup, deleteGroup } from './includes/temporary-group.js'

function dateOffsetISO(daysFromNow: number): string {
  const d = new Date()
  d.setUTCDate(d.getUTCDate() + daysFromNow)
  return d.toISOString().slice(0, 10)
}

test.describe('Warranty coverage (#3288)', () => {
  test('counts today, tomorrow and the 60-day threshold as covered everywhere', async ({
    page,
    request,
  }) => {
    const auth = await extractApiAuth(page)
    const group = await createGroup(request, auth)
    try {
      const { areaId } = await ensureLocationAndArea(request, auth, group.slug)
      const seeds: [string, number | undefined][] = [
        ['Ends today', 0],
        ['Ends tomorrow', 1],
        ['Ends on day 60', 60],
        ['Ends on day 61', 61],
        ['Ended yesterday', -1],
        ['No end date', undefined],
      ]
      const ids: Record<string, string> = {}
      for (const [name, offset] of seeds) {
        const { id } = await createCommodityViaAPI(request, auth, group.slug, {
          name,
          areaId,
          warrantyExpiresAt: offset === undefined ? undefined : dateOffsetISO(offset),
        })
        ids[name] = id
      }

      // Reports & Analytics: four covered, three of them end soon.
      await page.goto(`/g/${encodeURIComponent(group.slug)}/reports`)
      const covered = page.getByTestId('dashboard-covered-warranties')
      await expect(covered).toContainText('Covered today')
      await expect(covered).toContainText('4')
      await expect(covered).toContainText('3 end within 60 days')
      await expect(page.getByTestId('dashboard-expired-warranties')).toContainText('1')
      // The chart's ranges are disjoint and add up to six items.
      const health = page.getByTestId('dashboard-warranty-health')
      await expect(health.getByTestId('dashboard-warranty-health-active')).toContainText(
        /More than 60 days left\s*1/,
      )
      await expect(health.getByTestId('dashboard-warranty-health-expiring')).toContainText(
        /Ends within 60 days\s*3/,
      )
      await expect(health.getByTestId('dashboard-warranty-health-expired')).toContainText('1')
      await expect(health.getByTestId('dashboard-warranty-health-none')).toContainText(
        /No end date\s*1/,
      )

      // The card opens the same four items.
      await covered.click()
      await expect(page).toHaveURL(/\/warranties\?tab=covered$/)
      await expect(page.getByTestId('warranties-tab-covered')).toHaveAttribute(
        'aria-selected',
        'true',
      )
      const list = page.getByTestId('warranties-list')
      await expect(list.getByRole('link')).toHaveCount(4)
      for (const name of ['Ends today', 'Ends tomorrow', 'Ends on day 60', 'Ends on day 61']) {
        await expect(page.getByTestId(`warranties-row-${ids[name]}`)).toBeVisible()
      }
      await expect(page.getByTestId(`warranties-row-${ids['Ends today']}`)).toContainText(
        '0 days left',
      )

      // The Warranties summary is disjoint: 4 + 1 + 1 = 6 items.
      await expect(page.getByTestId('warranties-summary-covered')).toContainText('4')
      await expect(page.getByTestId('warranties-summary-covered-expiring')).toHaveText(
        '3 end within 60 days',
      )
      await expect(page.getByTestId('warranties-summary-expired')).toContainText('1')
      await expect(page.getByTestId('warranties-summary-none')).toContainText('1')
      await page.getByTestId('warranties-tab-expiring').click()
      await expect(list.getByRole('link')).toHaveCount(3)
      await expect(page.getByTestId(`warranties-row-${ids['Ends on day 61']}`)).toHaveCount(0)
      await page.getByTestId('warranties-tab-expired').click()
      await expect(page.getByTestId(`warranties-row-${ids['Ended yesterday']}`)).toContainText(
        '1 day ago',
      )
      await page.getByTestId('warranties-tab-none').click()
      await expect(page.getByTestId(`warranties-row-${ids['No end date']}`)).toBeVisible()

      // The profile uses the same two numbers.
      await page.goto(`/profile?g=${encodeURIComponent(group.slug)}`)
      await expect(page.getByTestId('profile-stat-covered-warranties')).toContainText(
        'Covered today',
      )
      await expect(page.getByTestId('profile-stat-covered-warranties-value')).toHaveText('4')
      await expect(page.getByTestId('profile-stat-expiring-warranties-value')).toHaveText('3')
    } finally {
      await deleteGroup(request, auth, group)
    }
  })
})
