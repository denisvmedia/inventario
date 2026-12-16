import { expect } from '@playwright/test'

import { test } from '../fixtures/app-fixture.js'
import { createCommodityViaAPI, ensureLocationAndArea, extractApiAuth } from './includes/commodities-api.js'
import { createGroup, deleteGroup } from './includes/temporary-group.js'

for (const theme of ['light', 'dark'] as const) {
  for (const viewport of [{ width: 390, height: 720 }, { width: 1366, height: 768 }]) {
    test(`first use by keyboard at ${viewport.width}px in ${theme} (#3280)`, async ({ page, request }) => {
      const auth = await extractApiAuth(page)
      const group = await createGroup(request, auth)
      const root = `/g/${encodeURIComponent(group.slug)}`
      const fits = async () => {
        await expect.poll(() => page.evaluate(() =>
          document.documentElement.scrollWidth <= document.documentElement.clientWidth
        )).toBe(true)
      }
      try {
        await page.setViewportSize(viewport)
        await page.emulateMedia({ colorScheme: theme })
        await page.goto(root)
        await expect(page.getByTestId('commodities-empty')).toBeVisible()
        await expect(page.locator('html')).toHaveClass(new RegExp(theme))
        await expect(page.getByTestId('commodities-add-button')).toBeVisible()
        await expect(page.getByTestId('commodities-search')).toHaveCount(0)
        await fits()

        await page.goto(root + '/locations')
        const locations = page.getByTestId('locations-empty')
        await expect(locations).toBeVisible()
        await expect(page.getByTestId('locations-search')).toHaveCount(0)
        await fits()
        await locations.getByTestId('locations-add-button').press('Enter')
        await expect(page.getByTestId('location-name-input')).toBeVisible()
        await page.keyboard.press('Escape')
        await expect(page).toHaveURL(root + '/locations')
        await expect(page.getByTestId('location-name-input')).toBeHidden()

        await page.goto(root + '/trash')
        await expect(page.getByTestId('trash-items-empty')).toBeVisible()
        await page.getByTestId('trash-tab-items').press('ArrowRight')
        const files = page.getByTestId('trash-files-empty')
        await expect(files).toBeVisible()
        await fits()
        await files.getByRole('link').press('Enter')
        await expect(page).toHaveURL(root + '/files')

        const { areaId } = await ensureLocationAndArea(request, auth, group.slug)
        const item = await createCommodityViaAPI(request, auth, group.slug, { name: 'Vacuum cleaner', areaId })
        await page.goto(root + '/commodities/' + item.id)
        await expect(page.getByTestId('reminders-empty')).toBeVisible()
        await fits()
        await page.getByTestId('reminder-add').press('Enter')
        await expect(page.getByTestId('reminder-title-input')).toBeVisible()
      } finally {
        await deleteGroup(request, auth, group)
      }
    })
  }
}
