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

  test('keeps location and search on group bookmarks and clears just the location', async ({ page }) => {
    await expect(page).toHaveURL(/\/commodities$/);
    const group = page.url().replace(/\/commodities$/, '');
    await page.goto(group + '?location=unknown&q=tool');
    await expect(page).toHaveURL(group + '/commodities?location=unknown&q=tool');
    await expect(page.getByTestId('commodities-search')).toHaveValue('tool');
    await page.getByTestId('inventory-summary').getByRole('button').click();
    await expect(page).toHaveURL(group + '/commodities?q=tool');
  });

  test('shows inventory statistics beside the insurance report', async ({ page }) => {
    await page.getByTestId('sidebar-reports-group').getByRole('link').click();
    await expect(page.locator('h1')).toHaveText('Reports & Analytics');
    await expect(page.getByTestId('reports-card-insurance')).toBeVisible();
    await expect(page.locator('[data-testid="dashboard-commodities-count"]')).toBeVisible();
    await expect(page.locator('[data-testid="dashboard-active-warranties"]')).toBeVisible();
    await expect(page.locator('[data-testid="dashboard-expired-warranties"]')).toBeVisible();
    await expect(page.locator('[data-testid="dashboard-total-value"]')).toBeVisible();
  });

  test('hero stat cards drill into the matching list pages (#1390)', async ({ page }) => {
    // Click each hero card and assert the resulting URL pathname +
    // query — the cards must land the user on the surface the issue
    // promises (items → /commodities, warranties → /warranties with
    // the right tab pre-selected, value → /commodities). The list
    // pages own their own e2e specs; this test only pins the routing
    // contract.
    await page.getByTestId('sidebar-reports-group').getByRole('link').click();
    await expect(page).toHaveURL(/\/reports$/);
    const startUrl = page.url();
    const groupPath = new URL(startUrl).pathname.replace(/\/reports$/, "");

    await page.locator('[data-testid="dashboard-commodities-count"]').click();
    await expect(page).toHaveURL(`${groupPath}/commodities?inactive=1`);

    await page.goto(startUrl);
    await page.locator('[data-testid="dashboard-active-warranties"]').click();
    await expect(page).toHaveURL(`${groupPath}/warranties?tab=active`);

    await page.goto(startUrl);
    await page.locator('[data-testid="dashboard-expired-warranties"]').click();
    await expect(page).toHaveURL(`${groupPath}/warranties?tab=expired`);

    await page.goto(startUrl);
    await page.locator('[data-testid="dashboard-total-value"]').click();
    await expect(page).toHaveURL(`${groupPath}/commodities?inactive=1`);
  });

});
