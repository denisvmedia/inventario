import {expect} from '@playwright/test';
import {test} from '../fixtures/app-fixture.js';
import {navigateTo, TO_HOME} from "./includes/navigate.js";

test.describe('Home Page', () => {
  test.beforeEach(async ({ page, recorder }) => {
    await navigateTo(page, recorder, TO_HOME);
  });

  test('opens one All Items destination with search, add and file intake', async ({ page }) => {
    await expect(page).toHaveURL(/\/commodities$/);
    await expect(page.locator('h1')).toHaveText('All Items');
    await expect(page.getByTestId('commodities-search')).toBeVisible();
    await expect(page.getByTestId('commodities-add-button')).toBeVisible();
    await expect(page.getByTestId('commodities-add-from-files')).toBeVisible();
    const inventory = page.getByTestId('sidebar-inventory-group');
    await expect(inventory.locator('a[aria-current=page]')).toHaveText('All Items');
    await expect(page.getByTestId('dashboard-total-value')).toHaveCount(0);
  });

  test('narrow translated headers leave room for their actions and tabs', async ({ page }) => {
    await expect(page).toHaveURL(/\/commodities$/);
    const root = page.url().replace(/\/commodities$/, '');
    await page.setViewportSize({ width: 320, height: 640 });
    await page.evaluate(() => localStorage.setItem('inventario-language', 'ru'));
    for (const [route, ready] of [
      ['commodities', 'commodities-add-button'],
      ['files', 'files-upload-cta'],
      ['locations', 'locations-add-button'],
      ['inbox', 'inbox-tabs'],
      ['warranties', 'warranties-tabs'],
      ['reports', 'reports-card-analytics'],
      ['reports/analytics', 'dashboard-total-value'],
    ]) {
      await page.goto(root + '/' + route);
      await expect(page.getByTestId(ready)).toBeVisible();
      await page.evaluate(() => document.fonts.ready);
      const header = page.locator('[data-slot="page-header"]').first();
      await expect(header.locator('h1')).toBeVisible();
      const overlaps = await header.evaluate((node) => {
        const title = node.querySelector('h1')!.getBoundingClientRect();
        return Array.from(node.querySelectorAll('button,a')).some((el) => {
          const r = el.getBoundingClientRect();
          return r.width > 0 && r.left < title.right && r.right > title.left &&
            r.top < title.bottom && r.bottom > title.top;
        });
      });
      expect(overlaps, route).toBe(false);
      const clipped = await page.locator('main [role="tab"], main [data-testid="recently-added-row"], main [data-testid="dashboard-expiring-warranty-row"]').evaluateAll((nodes) =>
        nodes.filter((el) => el.getBoundingClientRect().right > window.innerWidth + 1)
          .map((el) => el.getAttribute('data-testid'))
      );
      expect(clipped, route).toEqual([]);
      if (route === 'commodities') {
        await expect(page.getByTestId('commodities-toggle-filters')).toHaveAttribute('aria-expanded', 'false');
        await expect(page.getByTestId('commodities-search')).toBeInViewport();
      }
    }
  });

  test('keeps location and search on group bookmarks and clears just the location', async ({ page }) => {
    await expect(page).toHaveURL(/\/commodities$/);
    const group = page.url().replace(/\/commodities$/, '');
    await page.goto(group + '?location=unknown&q=tool');
    await expect(page).toHaveURL(group + '/commodities?location=unknown&q=tool');
    await expect(page.getByTestId('commodities-search')).toHaveValue('tool');
    await page.getByTestId('inventory-summary').getByRole('button').click();
    await expect(page).toHaveURL(group + '/commodities?q=tool');
  });

  test('opens Reports & Analytics on its tiles and the statistics on Analytics', async ({ page }) => {
    const reportsLink = page.getByTestId('sidebar-inventory-group').getByRole('link', { name: 'Reports & Analytics' });
    await reportsLink.click();
    await expect(page.locator('h1')).toHaveText('Reports & Analytics');
    const tiles = page.getByTestId('reports-tiles').getByRole('link');
    await expect(tiles).toHaveCount(2);
    await expect(tiles.nth(0)).toHaveAccessibleName('Analytics');
    await expect(tiles.nth(1)).toHaveAccessibleName('Insurance Report');
    await expect(page.getByTestId('page-dashboard')).toHaveCount(0);

    await tiles.nth(0).click();
    await expect(page).toHaveURL(/\/reports\/analytics$/);
    await expect(page.locator('h1')).toHaveText('Analytics');
    await expect(reportsLink).toHaveAttribute('aria-current', 'page');
    await expect(page.locator('[data-testid="dashboard-commodities-count"]')).toBeVisible();
    await expect(page.locator('[data-testid="dashboard-covered-warranties"]')).toBeVisible();
    await expect(page.locator('[data-testid="dashboard-expired-warranties"]')).toBeVisible();
    await expect(page.locator('[data-testid="dashboard-total-value"]')).toBeVisible();
  });

  test('hero stat cards drill into the matching list pages (#1390)', async ({ page }) => {
    // Click each hero card and assert the resulting URL pathname +
    // query — the cards must land the user on the surface the issue
    // promises (items → /commodities, covered warranties → the
    // Warranties page's Covered tab, expired warranties → /commodities
    // with the Expired warranty filter, value → /commodities). The list
    // pages own their own e2e specs; this test only pins the routing
    // contract.
    await page.getByTestId('sidebar-inventory-group').getByRole('link', { name: 'Reports & Analytics' }).click();
    await page.getByTestId('reports-card-analytics').getByRole('link').click();
    await expect(page).toHaveURL(/\/reports\/analytics$/);
    const startUrl = page.url();
    const groupPath = new URL(startUrl).pathname.replace(/\/reports\/analytics$/, "");

    await page.locator('[data-testid="dashboard-commodities-count"]').click();
    await expect(page).toHaveURL(`${groupPath}/commodities?inactive=1`);

    await page.goto(startUrl);
    await page.locator('[data-testid="dashboard-covered-warranties"]').click();
    await expect(page).toHaveURL(`${groupPath}/warranties?tab=covered`);

    await page.goto(startUrl);
    await page.locator('[data-testid="dashboard-expired-warranties"]').click();
    await expect(page).toHaveURL(`${groupPath}/commodities?warranty=expired`);

    await page.goto(startUrl);
    await page.locator('[data-testid="dashboard-total-value"]').click();
    await expect(page).toHaveURL(`${groupPath}/commodities`);
  });

});
