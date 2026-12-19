/**
 * Add item by keyboard and on a phone (#3297, #3302).
 *
 * Closing the dialog gives the focus back to the control that opened it:
 * the list's Add item, the sidebar's or the dashboard's, whichever was used.
 * Without one (the dialog opened from the address) the list's Add item takes
 * it, and an item that was added opens with the focus on its name. A simple
 * item is
 * added from Basics in one action, with AI scanning on (the mock provider
 * of the e2e stack) and off.
 *
 * Every test runs in a group of its own, removed at the end, so the items
 * and drafts it makes never show in another spec's lists.
 */
import { expect, type Locator, type Page } from '@playwright/test';

import { test } from '../fixtures/app-fixture.js';
import {
  createCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  type ApiAuth,
} from './includes/commodities-api.js';
import { createGroup, deleteGroup, type Group } from './includes/temporary-group.js';
import { describeFocus, tabKey, tabTo } from '../utils/keyboard.js';

let auth: ApiAuth;
let group: Group;

test.beforeEach(async ({ page, request }) => {
  auth = await extractApiAuth(page);
  group = await createGroup(request, auth);
});

test.afterEach(async ({ request }) => {
  await deleteGroup(request, auth, group);
});

function itemsPath() {
  return `/g/${encodeURIComponent(group.slug)}/commodities`;
}

async function openItems(page: Page) {
  await page.goto(itemsPath());
  await expect(page.getByTestId('commodities-add-button')).toBeEnabled();
}

// scanOff answers the group's intake limits with AI scanning off, as for a
// tenant with no AI provider (#3169).
async function scanOff(page: Page) {
  await page.route('**/api/v1/g/*/intake/limits', async (route) => {
    const response = await route.fetch();
    const json = await response.json();
    json.data.attributes.enabled = false;
    await route.fulfill({ response, json });
  });
}

const dialog = (page: Page) => page.getByTestId('commodity-form-dialog');
const nameField = (page: Page) => page.locator('#commodity-name');

// openWith tabs to a launcher and presses Enter on it. The tooltips Tab
// opened on its way (Search, Theme) are gone first: one still playing its
// closing animation when the dialog opens takes the first Escape.
async function openWith(page: Page, launcher: Locator, { backwards = false } = {}) {
  await tabTo(page, launcher, { backwards });
  await expect(page.locator('[data-radix-popper-content-wrapper]')).toHaveCount(0);
  await press(launcher, 'Enter');
  await expect(dialog(page)).toBeVisible();
}

// press presses a key on the focused control, which must be `target`.
async function press(target: Locator, key: string) {
  await expect(target).toBeFocused();
  await target.page().keyboard.press(key);
}

// fillManually leaves the AI offer for Basics by keyboard.
async function fillManually(page: Page) {
  const manual = dialog(page).getByTestId('commodity-form-ai-fill-manually');
  await tabTo(page, manual);
  await press(manual, 'Enter');
  await expect(nameField(page)).toBeVisible();
}

// pickType opens the type field by keyboard and picks Other.
async function pickType(page: Page) {
  const type = page.locator('#commodity-type');
  await tabTo(page, type);
  await press(type, 'Enter');
  const option = page.getByRole('listbox').getByRole('option', { name: /^Other$/ });
  // Typing the name goes straight to the option. Stepping down with the
  // arrow keys sometimes stops at the last visible option in Chromium while
  // the list grows on scroll.
  await page.keyboard.type('Other');
  await press(option, 'Enter');
  await expect(type).toContainText('Other');
}

// addByKeyboard adds an item named `name` of type Other from Basics, opened
// with `launcher`, and checks that its page opens with the focus on the name.
async function addByKeyboard(
  page: Page,
  launcher: Locator,
  name: string,
  { backwards = false } = {},
) {
  await openWith(page, launcher, { backwards });
  await fillManually(page);
  await tabTo(page, nameField(page));
  await page.keyboard.type(name);
  await pickType(page);
  const submit = dialog(page).getByTestId('commodity-form-submit');
  await tabTo(page, submit);
  await press(submit, 'Enter');
  const heading = page.getByTestId('commodity-detail-name');
  await expect(heading).toHaveText(name);
  await expect(heading).toBeFocused();
  await page.waitForTimeout(300);
  await expect(heading, `focus moved to ${await describeFocus(page)}`).toBeFocused();
}

async function expectClosedOnto(page: Page, target: Locator) {
  await expect(dialog(page)).toBeHidden();
  await expect(target).toBeFocused();
  // The focus stays there once everything has settled.
  await page.waitForTimeout(300);
  await expect(target, `focus moved to ${await describeFocus(page)}`).toBeFocused();
}

test.describe('Add item dialog: focus after closing (#3302)', () => {
  test('Escape on an untouched form returns to the list Add item', async ({ page }) => {
    await openItems(page);
    const add = page.getByTestId('commodities-add-button');
    await openWith(page, add);
    await page.keyboard.press('Escape');
    await expectClosedOnto(page, add);
    // The next Tab goes on from the launcher, not from the top of the app.
    await page.keyboard.press(tabKey(page));
    await expect(page.getByTestId('sidebar-add-item')).not.toBeFocused();
    expect(await describeFocus(page)).not.toBe('<body>');
  });

  test('Cancel returns to the sidebar Add item, not the list one', async ({ page }) => {
    await openItems(page);
    const sidebarAdd = page.getByTestId('sidebar-add-item');
    await openWith(page, sidebarAdd);
    await expect(page).toHaveURL(/\/commodities\/new$/);
    const cancel = dialog(page).getByRole('button', { name: 'Cancel', exact: true });
    await tabTo(page, cancel);
    await press(cancel, 'Enter');
    await expectClosedOnto(page, sidebarAdd);
    await expect(page).toHaveURL(new RegExp(`${itemsPath()}$`));
  });

  test('Keep editing returns to the form, Discard to the launcher', async ({ page }) => {
    await openItems(page);
    const add = page.getByTestId('commodities-add-button');
    await openWith(page, add);
    await fillManually(page);
    await tabTo(page, nameField(page));
    await page.keyboard.type('Unfinished lamp');
    await page.keyboard.press('Escape');

    const confirm = page.getByTestId('commodity-form-close-confirm');
    await expect(confirm).toBeVisible();
    const keep = confirm.getByTestId('commodity-form-close-confirm-cancel');
    await tabTo(page, keep);
    await press(keep, 'Enter');
    await expect(confirm).toBeHidden();
    await expect(nameField(page)).toBeFocused();
    await expect(nameField(page)).toHaveValue('Unfinished lamp');

    await page.keyboard.press('Escape');
    await expect(confirm).toBeVisible();
    const discard = confirm.getByTestId('commodity-form-close-confirm-discard');
    await tabTo(page, discard);
    await press(discard, 'Enter');
    await expect(confirm).toBeHidden();
    await expectClosedOnto(page, add);
  });

  test('Save as draft returns to the sidebar Add item', async ({ page }) => {
    await openItems(page);
    const sidebarAdd = page.getByTestId('sidebar-add-item');
    await openWith(page, sidebarAdd);
    await fillManually(page);
    await tabTo(page, nameField(page));
    await page.keyboard.type('Lamp for later');
    await page.keyboard.press('Escape');

    const confirm = page.getByTestId('commodity-form-close-confirm');
    const save = confirm.getByTestId('commodity-form-close-confirm-save');
    await tabTo(page, save);
    const saved = page.waitForResponse(
      (r) => /\/drafts$/.test(new URL(r.url()).pathname) && r.request().method() === 'POST',
    );
    await press(save, 'Enter');
    expect((await saved).status()).toBe(201);
    await expectClosedOnto(page, sidebarAdd);
  });

  test('a dialog opened from the address closes onto the list Add item', async ({ page }) => {
    await page.goto(`${itemsPath()}/new`);
    await expect(dialog(page)).toBeVisible();
    await page.keyboard.press('Escape');
    await expect(page).toHaveURL(new RegExp(`${itemsPath()}$`));
    await expectClosedOnto(page, page.getByTestId('commodities-add-button'));
  });
});

test.describe('Add a simple item from Basics (#3297)', () => {
  test('by keyboard with AI scanning on: one action, focus on the new item', async ({ page }) => {
    await openItems(page);
    const add = page.getByTestId('commodities-add-button');
    await openWith(page, add);
    await fillManually(page);
    await tabTo(page, nameField(page));
    await page.keyboard.type('Kitchen scale with a tare button');
    await pickType(page);
    await expect(page.locator('#commodity-short-name')).toHaveValue('Kitchen scale with a');

    const submit = dialog(page).getByTestId('commodity-form-submit');
    await expect(submit).toHaveText('Add item');
    await tabTo(page, submit);
    const created = page.waitForResponse(
      (r) => /\/promote$/.test(new URL(r.url()).pathname) && r.request().method() === 'POST',
    );
    await press(submit, 'Enter');
    expect((await created).ok()).toBe(true);

    await expect(page).toHaveURL(/\/commodities\/[0-9a-f-]{36}$/);
    const name = page.getByTestId('commodity-detail-name');
    await expect(name).toHaveText('Kitchen scale with a tare button');
    await expect(name).toBeFocused();
    await page.waitForTimeout(300);
    await expect(name, `focus moved to ${await describeFocus(page)}`).toBeFocused();
  });

  test('two items in a row, the second added over the first', async ({ page }) => {
    await openItems(page);
    await addByKeyboard(page, page.getByTestId('commodities-add-button'), 'Kitchen scale');
    const first = page.url();
    // The sidebar's Add item, back up from the first item's name, opens the
    // dialog over that page, which the second item then replaces.
    await addByKeyboard(page, page.getByTestId('sidebar-add-item'), 'Bread knife', {
      backwards: true,
    });
    expect(page.url()).not.toBe(first);
  });

  test('by keyboard with AI scanning off: Basics opens first and the notice stays below', async ({
    page,
  }) => {
    await scanOff(page);
    await openItems(page);
    const add = page.getByTestId('commodities-add-button');
    await openWith(page, add);
    await expect(nameField(page)).toBeVisible();
    const notice = dialog(page).getByTestId('ai-scan-unavailable-notice');
    await expect(notice).toHaveText("AI scanning isn't available here, so fill in the details by hand.");
    const [nameBox, noticeBox] = [await nameField(page).boundingBox(), await notice.boundingBox()];
    expect(noticeBox!.y).toBeGreaterThan(nameBox!.y);

    await tabTo(page, nameField(page));
    await page.keyboard.type('Bread knife');
    await pickType(page);
    const submit = dialog(page).getByTestId('commodity-form-submit');
    await tabTo(page, submit);
    await press(submit, 'Enter');
    await expect(page.getByTestId('commodity-detail-name')).toBeFocused();
    await expect(page.getByTestId('commodity-detail-name')).toHaveText('Bread knife');
  });
});

test.describe('Add a simple item on a phone (#3297)', () => {
  test.use({ viewport: { width: 360, height: 740 }, hasTouch: true });

  // The controls a phone user needs on Basics are on the screen, and the
  // name is the first field, with nothing above it but the dialog chrome.
  async function checkBasics(page: Page) {
    const name = nameField(page);
    const submit = dialog(page).getByTestId('commodity-form-submit');
    await expect(name).toBeInViewport();
    await expect(submit).toBeInViewport({ ratio: 1 });
    for (const button of await dialog(page).locator('[data-slot="dialog-footer"] button:visible').all()) {
      const box = (await button.boundingBox())!;
      expect(box.x).toBeGreaterThanOrEqual(0);
      expect(box.x + box.width).toBeLessThanOrEqual(360);
    }
    const stepper = dialog(page).getByRole('list', { name: /steps/i });
    const gap = (await name.boundingBox())!.y - (await stepper.boundingBox())!.y;
    // The stepper, the draft switch and the Name label take about 150 px;
    // the AI notice that stood above the name added about 130 px more.
    expect(gap).toBeLessThan(200);
  }

  test('Escape returns to the dashboard Add item', async ({ page }) => {
    await page.goto(`/g/${encodeURIComponent(group.slug)}/reports/analytics`);
    const cta = page.getByTestId('dashboard-mobile-add-item');
    await openWith(page, cta);
    await page.keyboard.press('Escape');
    await expect(page).toHaveURL(/\/reports\/analytics$/);
    await expectClosedOnto(page, cta);
  });

  test('closing the dialog leaves a scrolled list where it was', async ({ page, request }) => {
    const { areaId } = await ensureLocationAndArea(request, auth, group.slug);
    for (let i = 1; i <= 24; i++) {
      await createCommodityViaAPI(request, auth, group.slug, { name: `Shelf item ${i}`, areaId });
    }
    await openItems(page);
    await expect(page.getByText('Shelf item 24')).toBeVisible();
    await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
    const scrolled = await page.evaluate(() => window.scrollY);
    expect(scrolled).toBeGreaterThan(300);

    // The phone's sidebar closes as the dialog opens, so its Add item is
    // gone when the dialog closes. The focus goes back to the menu button
    // that opened the sidebar, or to the page when a tap left the button
    // without the focus (WebKit), and the list stays where it was.
    await page.locator('[data-sidebar="trigger"]').tap();
    await page.getByTestId('sidebar-add-item').tap();
    await expect(dialog(page)).toBeVisible();
    await dialog(page).getByRole('button', { name: 'Cancel', exact: true }).tap();
    await expect(dialog(page)).toBeHidden();
    await expect(page).toHaveURL(new RegExp(`${itemsPath()}$`));
    await page.waitForTimeout(300);
    expect(await describeFocus(page)).not.toBe('<body>');
    expect(await page.evaluate(() => window.scrollY)).toBeCloseTo(scrolled, -1);
  });

  for (const scanning of ['on', 'off'] as const) {
    test(`with AI scanning ${scanning}`, async ({ page }) => {
      if (scanning === 'off') await scanOff(page);
      await openItems(page);
      await page.getByTestId('commodities-add-button').tap();
      if (scanning === 'on') {
        await dialog(page).getByTestId('commodity-form-ai-fill-manually').tap();
      }
      await expect(nameField(page)).toBeVisible();
      await checkBasics(page);
      await nameField(page).tap();
      await page.keyboard.type(`Phone item, scanning ${scanning}`);
      await page.locator('#commodity-type').tap();
      await page.getByRole('listbox').getByRole('option', { name: /^Other$/ }).tap();
      await dialog(page).getByTestId('commodity-form-submit').tap();
      await expect(page.getByTestId('commodity-detail-name')).toHaveText(
        `Phone item, scanning ${scanning}`,
      );
    });
  }
});
