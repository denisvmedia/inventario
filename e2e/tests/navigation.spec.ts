import { expect } from '@playwright/test';
import { test } from '../fixtures/app-fixture.js';
import { checkSettingsRequired } from './includes/settings-check.js';
import { navigateWithAuth } from './includes/auth.js';

test.describe('Application Navigation', () => {
  test.beforeEach(async ({ page }) => {
    await checkSettingsRequired(page);
  });

  test('should load the home page', async ({ page }) => {
    // Navigate to home page with authentication (required since Phase 4)
    await navigateWithAuth(page, '/');

    // Verify the home page loaded correctly
    await expect(page.locator('h1')).toContainText('All Items');

    const sidebar = page.locator('[data-slot="sidebar"]').first();
    await expect(sidebar).toBeVisible();
    await expect(sidebar.getByRole('link', { name: /^Reports & Analytics$/ })).toBeVisible();
    await expect(sidebar.getByRole('link', { name: /^Locations$/ })).toBeVisible();
    await expect(sidebar.getByRole('link', { name: /^All Items$/ })).toBeVisible();
    await expect(sidebar.getByRole('link', { name: /^Files$/ })).toBeVisible();
    // Group administration folds behind its section label.
    await expect(sidebar.getByRole('link', { name: /^Group settings$/ })).toBeHidden();
    await sidebar.getByRole('button', { name: 'Group', exact: true }).click();
    await expect(sidebar.getByRole('link', { name: /^Group settings$/ })).toBeVisible();

    await expect(sidebar.getByRole('link', {name:'All Items'})).toHaveAttribute('aria-current', 'page');
    await expect(page.getByTestId('commodities-search')).toBeVisible();
  });

  test('should navigate to locations page', async ({ page }) => {
    // Navigate to locations page with authentication
    await navigateWithAuth(page, '/locations');

    // Verify we're on the locations page
    await expect(page).toHaveURL(/\/locations/);
    await expect(page.locator('h1')).toContainText('Locations');
  });

  test('should navigate to commodities page', async ({ page }) => {
    // Navigate to commodities page with authentication. The React port
    // landed the items list under "Items" copy (`commodities:list.heading`)
    // — same surface, terser label.
    await navigateWithAuth(page, '/commodities');

    // Verify we're on the commodities page
    await expect(page).toHaveURL(/\/commodities/);
    await expect(page.locator('h1')).toContainText('Items');
  });

});
