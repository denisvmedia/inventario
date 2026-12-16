import { expect, type Locator, type Page } from '@playwright/test';
import { test } from '../fixtures/app-fixture.js';
import { navigateWithAuth } from './includes/auth.js';

// Keep the seeded group intact. Only vary the labels and membership shown
// in this browser, including on the requests made after a cold reload.
async function localize(page: Page, language: string, role: string, name: string) {
  await page.route('**/api/v1/groups', async (route) => {
    const response = await route.fetch();
    const json = await response.json();
    for (const group of json.data) group.attributes.name = name;
    await route.fulfill({ response, json });
  });
  await page.route('**/api/v1/groups/*/members', async (route) => {
    const response = await route.fetch();
    const json = await response.json();
    for (const member of json.data) member.attributes.role = role;
    await route.fulfill({ response, json });
  });
  await page.route('**/api/v1/g/*/settings', async (route) => {
    const response = await route.fetch();
    const json = { ...(await response.json()), appearanceLanguage: language };
    await route.fulfill({ response, json });
  });
}

async function expectInside(controls: Locator) {
  await expect
    .poll(() =>
      controls.evaluateAll((elements) => {
        const viewport = window.visualViewport!;
        return elements
          .filter((element) => {
            const { left, right, top, bottom } = element.getBoundingClientRect();
            return (
              left < viewport.offsetLeft - 1 ||
              right > viewport.offsetLeft + viewport.width + 1 ||
              top < viewport.offsetTop - 1 ||
              bottom > viewport.offsetTop + viewport.height + 1
            );
          })
          .map((element) => element.outerHTML.slice(0, 130));
      }),
    )
    .toEqual([]);
}

async function checkDialog(dialog: Locator) {
  const close = dialog.locator('[data-slot="dialog-header"] button');
  const actions = dialog.locator('[data-slot="dialog-footer"] button:visible');
  await expect(close).toBeVisible();
  await expect(actions.last()).toBeVisible();
  await expectInside(close.or(actions).or(dialog));
  await expect.poll(() => dialog.evaluate((el) => el.scrollWidth - el.clientWidth)).toBe(0);
}

test.describe('Narrow inventory screens (#3287)', () => {
  test.use({ hasTouch: true });

  for (const [language, role, roleLabel] of [
    ['ru', 'owner', 'Владелец'],
    ['ru', 'viewer', 'Наблюдатель'],
    ['cs', 'owner', 'Vlastník'],
    ['cs', 'viewer', 'Pozorovatel'],
    ['en', 'owner', 'Owner'],
    ['en', 'viewer', 'Viewer'],
  ]) {
    test(`${language} ${role} can reach the toolbar with a long group name`, async ({ page }) => {
      const name = 'Квартира в Праге — ' + 'A'.repeat(48);
      await navigateWithAuth(page, '/commodities');
      await localize(page, language, role, name);
      const title = page.getByTestId('topbar-title');
      const header = page.locator('header').filter({ has: title });
      for (const width of [360, 320, 390]) {
        await page.setViewportSize({ width, height: 740 });
        await page.reload();
        await expect(header.getByTestId('current-role')).toHaveText(roleLabel);
        await expect(header.locator('.group-selector__name')).toHaveText(name);
        await expect(header.getByTestId('header-search-compact')).toBeVisible();
        await expect(title).not.toBeEmpty();
        await expect.poll(() => title.evaluate((el) => el.clientWidth >= el.scrollWidth)).toBe(true);
        await expectInside(header.locator('button:visible').or(header));
        expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(width);
        await header.locator('.group-selector__trigger').click();
        const group = page.locator('.group-selector__item').first();
        await expect(group).toContainText(name);
        await expectInside(group);
        await page.keyboard.press('Escape');

        if (role === 'viewer') continue;
        const add = page.getByTestId('commodities-add-button');
        const heading = page.getByRole('heading', { level: 1 }).first();
        await expect(heading).toBeVisible();
        expect((await add.boundingBox())!.y).toBeGreaterThan((await heading.boundingBox())!.y);
        await add.click();
        const dialog = page.getByTestId('commodity-form-dialog');
        const manual = dialog.getByTestId('commodity-form-ai-fill-manually');
        const basics = dialog.getByTestId('commodity-form-basics-step');
        await expect(manual.or(basics)).toBeVisible();
        if (await manual.isVisible()) await manual.click();
        await expect(dialog.getByTestId('commodity-form-next')).toBeVisible();
        await checkDialog(dialog);
        await basics.locator('input:visible').first().focus();
        await page.setViewportSize({ width, height: 420 });
        await checkDialog(dialog);
        await dialog.locator('[data-slot="dialog-header"] button').click();
        await expect(dialog).toBeHidden();
      }
    });
  }
});
