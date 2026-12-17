import { expect } from '@playwright/test'

import { test } from '../fixtures/app-fixture.js'
import { gotoScoped } from './includes/group-url.js'
import { navigateTo, TO_HOME } from './includes/navigate.js'

// Wait for the seeded card and exercise its actual checkbox. Counting
// legacy selectors before data arrived skipped both smoke tests.
test.describe('Bulk actions — selection UX', () => {
  for (const list of ['commodities', 'files'] as const) {
    test(`${list} card selection opens and closes the bulk bar`, async ({ page, recorder }) => {
      await navigateTo(page, recorder, TO_HOME)
      await expect(page).toHaveURL(/\/commodities$/)
      await gotoScoped(page, `/${list}?view=grid`)
      const checkbox = list === 'commodities'
        ? page.getByTestId('commodity-card').first().getByTestId('commodity-select')
        : page.getByTestId('files-grid').getByTestId(/^file-card-checkbox-/).first()
      const bar = page.getByTestId(`${list}-bulk-bar`)
      await expect(checkbox).toBeVisible()
      await expect(bar).toBeHidden()

      await checkbox.click()
      await expect(checkbox).toBeChecked()
      await expect(bar).toBeVisible()
      await expect(bar).toContainText('1')
      await expect(bar.getByTestId(`${list}-bulk-delete`)).toBeVisible()
      await expect(bar.getByTestId(`${list}-bulk-move`)).toBeVisible()

      await checkbox.click()
      await expect(checkbox).not.toBeChecked()
      await expect(bar).toBeHidden()
    })
  }
})
