/**
 * Keyboard-only walk of the main flows, and the checks a screen reader
 * depends on (#3098).
 *
 * Each flow is driven with the keyboard alone: Tab and Shift+Tab to move,
 * Enter and Space to act, the arrow keys inside menus and lists, Escape to
 * close. Text is typed into the field that has the focus; nothing is clicked
 * or filled through a locator. After each step the spec checks where the
 * focus is: in a dialog that opens, back on the control that opened it when
 * it closes, on the page heading when an action replaces the control that
 * had it, and on the line that names the new step when a wizard changes its
 * step, never on <body>. `tabTo` fails with the path the focus took
 * when a control cannot be reached or does not show its focus.
 *
 * What a screen reader announces is checked through the accessibility tree:
 * dialogs are named and described, toasts land in the app's polite live
 * region once the focus has settled (Sonner's own list is not live, so a
 * toast is said once), a field with an error is marked invalid and points at the error
 * or the error is an alert, and the item list says how many items a search
 * found and how many are selected. A page opened from the sidebar or one of
 * its menus puts the focus on its heading, which a screen reader reads out
 * with the page's name. Listening with VoiceOver stays a manual step.
 *
 * Every test that writes runs in a group of its own, removed at the end.
 */
import { expect, test as base, type Locator, type Page } from '@playwright/test';
import { fileURLToPath } from 'node:url';

import { test } from '../fixtures/app-fixture.js';
import { TEST_CREDENTIALS } from './includes/auth.js';
import { loginAsOperator } from './includes/backoffice.js';
import {
  createCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  resolveActiveGroup,
  type ApiAuth,
} from './includes/commodities-api.js';
import { createGroup, deleteGroup, type Group } from './includes/temporary-group.js';
import { describeFocus, expectFocusVisible, retype, tabKey, tabTo } from '../utils/keyboard.js';

const PHOTO = fileURLToPath(new URL('../fixtures/files/image.jpg', import.meta.url));

/** Sonner's list of toasts, which a toast shows in. */
function toastList(page: Page): Locator {
  return page.locator('section[aria-label^="Notifications"]');
}

/**
 * A toast is announced once: its text lands in the app's polite live region
 * after the focus has settled, and Sonner's list is not a live region of
 * its own.
 */
async function expectToastAnnounced(page: Page, text: string | RegExp) {
  await expect(page.locator('[role="log"][aria-live="polite"]')).toContainText(text);
  await expect(toastList(page)).toHaveAttribute('aria-live', 'off');
}

/** Presses `key` on the focused control, which must be `target`. */
async function press(target: Locator, key: string) {
  await expect(target).toBeFocused();
  await target.page().keyboard.press(key);
}

/** The focus is on a control or a heading, not dropped on <body>. */
async function expectFocusKept(page: Page) {
  await expect
    .poll(() => describeFocus(page), { message: 'the focus is not on <body>' })
    .not.toBe('<body>');
}

/** The heading of the page has the focus, once everything has settled. */
async function expectHeadingFocused(page: Page, name: string | RegExp) {
  const heading = page.locator('main h1').filter({ hasText: name }).first();
  await expect(heading, `focus is on ${await describeFocus(page)}`).toBeFocused();
  await page.waitForTimeout(300);
  await expect(heading, `focus moved to ${await describeFocus(page)}`).toBeFocused();
}

/** The New export step list's entry for the step shown has the focus, once everything has settled. */
async function expectStepFocused(page: Page, step: string) {
  const current = page.getByTestId('wizard-steps').locator('li[aria-current="step"]');
  await expect(current).toContainText(step);
  await expect(current, `focus is on ${await describeFocus(page)}`).toBeFocused();
  await page.waitForTimeout(300);
  await expect(current, `focus moved to ${await describeFocus(page)}`).toBeFocused();
}

/**
 * Opens a dialog with Enter on `trigger`, checks that it is named and
 * described, and that the focus moved into it.
 */
async function openDialog(trigger: Locator, name: string | RegExp): Promise<Locator> {
  const page = trigger.page();
  // A tooltip Tab opened on the way and still closing would take the
  // dialog's first Escape.
  await expect(page.locator('[data-slot="tooltip-content"]')).toHaveCount(0);
  await press(trigger, 'Enter');
  const dialog = page.getByRole('dialog', { name });
  await expect(dialog).toBeVisible();
  await expect(dialog).toHaveAccessibleDescription(/\S/);
  await expect
    .poll(() => dialog.evaluate((d) => d.contains(document.activeElement)), {
      message: 'the focus moves into the dialog',
    })
    .toBe(true);
  return dialog;
}

/** A field with an error is invalid, and the error is read with it or as an alert. */
async function expectFieldError(field: Locator, message: string | RegExp) {
  await expect(field).toHaveAttribute('aria-invalid', 'true');
  const description = await field.evaluate((el) => {
    const ids = (el.getAttribute('aria-describedby') ?? '').split(/\s+/).filter(Boolean);
    return ids.map((id) => document.getElementById(id)?.textContent ?? '').join(' ');
  });
  if (typeof message === 'string' ? description.includes(message) : message.test(description)) {
    return;
  }
  const exact =
    typeof message === 'string'
      ? new RegExp(`^${message.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}$`)
      : message;
  await expect(field.page().getByRole('alert').filter({ hasText: exact })).toBeVisible();
}

/** Tab on the last control before the toasts reaches a toast, and the next Tab leaves it. */
async function expectToastsDoNotTrap(page: Page, toast: string) {
  const item = toastList(page).locator('[data-sonner-toast]').filter({ hasText: toast });
  await expect(item).toBeVisible();
  // Where the focus was before the Tab that reached the toast; the start,
  // when that was the first Tab.
  const start = await describeFocus(page);
  const path: string[] = [];
  for (let i = 0; i < 80 && !(await item.evaluate((el) => el === document.activeElement)); i++) {
    await page.keyboard.press(tabKey(page));
    path.push(await describeFocus(page));
  }
  await expect(item, `Tab did not reach the toast:\n${path.join('\n')}`).toBeFocused();
  const before = path.at(-2) ?? start;
  await page.keyboard.press(tabKey(page));
  const after = await describeFocus(page);
  expect(after, 'Tab on the toast goes on instead of back').not.toBe(before);
  await expect(item).not.toBeFocused();
}

/** Presses Tab until `item`, a toast, has the focus; returns the stop before it. */
async function tabToToast(page: Page, item: Locator): Promise<string> {
  const path: string[] = [await describeFocus(page)];
  for (let i = 0; i < 80 && !(await item.evaluate((el) => el === document.activeElement)); i++) {
    await page.keyboard.press(tabKey(page));
    path.push(await describeFocus(page));
  }
  await expect(item, `Tab did not reach the toast:\n${path.join('\n')}`).toBeFocused();
  return path[path.length - 2];
}

let auth: ApiAuth;
let group: Group | undefined;

/** Creates the test's own group, which afterEach removes. */
async function useGroup(page: Page, request: Parameters<typeof createGroup>[0]): Promise<Group> {
  auth = await extractApiAuth(page);
  group = await createGroup(request, auth);
  return group;
}

function groupPath(g: Group, path: string) {
  return `/g/${encodeURIComponent(g.slug)}/${path}`;
}

base.describe('keyboard-only walk: sign in', () => {
  base('errors are announced and a refused sign-in keeps the place', async ({ page }) => {
    await page.goto('/login');
    const email = page.getByLabel('Email');
    const password = page.getByLabel('Password', { exact: true });
    const submit = page.getByRole('button', { name: 'Sign in', exact: true });

    await tabTo(page, submit);
    await press(submit, 'Enter');
    await expect(email).toBeFocused();
    await expectFieldError(email, /required/i);
    await expectFieldError(password, /required/i);

    await page.keyboard.type(TEST_CREDENTIALS.email);
    await tabTo(page, password);
    await page.keyboard.type('not-the-password');
    await press(password, 'Enter');
    await expect(
      page.getByRole('alert').filter({ hasText: /invalid|incorrect|check/i }),
    ).toBeVisible();
    // The form locked itself while the request ran; the field comes back
    // with the focus.
    await expect(password, `focus is on ${await describeFocus(page)}`).toBeFocused();

    await retype(page, TEST_CREDENTIALS.password);
    await press(password, 'Enter');
    await expect(page).toHaveURL(/\/g\/[^/]+/, { timeout: 15_000 });
  });
});

test.describe('keyboard-only walk', () => {
  // The fixture signs in with a click, which leaves the pointer over the
  // page, where a menu or a list can open under it and take the focus.
  test.beforeEach(async ({ page }) => {
    await page.mouse.move(0, 0);
  });

  test.afterEach(async ({ request }) => {
    if (group) await deleteGroup(request, auth, group);
    group = undefined;
  });

  test('create a group', async ({ page, request }) => {
    const g = await useGroup(page, request);
    await page.goto(groupPath(g, 'commodities'));
    await expect(page.getByTestId('commodities-add-button')).toBeEnabled();

    const switcher = page
      .locator('[data-slot=sidebar]')
      .getByRole('button', { name: /Switch group/ })
      .first();
    await tabTo(page, switcher);
    await press(switcher, 'Enter');
    const create = page.getByRole('menuitem', { name: 'Create new group' });
    await expect(create).toBeVisible();
    // Typeahead, as in a native menu.
    await page.keyboard.type('Create');
    await press(create, 'Enter');
    await expect(page).toHaveURL(/\/groups\/new/);

    const name = page.getByLabel('Group name');
    const submit = page.getByRole('button', { name: 'Create group' });
    await tabTo(page, submit);
    await press(submit, 'Enter');
    await expect(name).toBeFocused();
    await expectFieldError(name, 'Group name is required');

    const groupName = `Keyboard group ${Date.now()}`;
    await page.keyboard.type(groupName);
    await tabTo(page, submit);
    await press(submit, 'Enter');
    await expect(page).not.toHaveURL(/\/groups\/new/);
    const created = {
      id: '',
      name: groupName,
      slug: decodeURIComponent(page.url().split('/g/')[1].split('/')[0]),
    };
    try {
      await expectToastAnnounced(page, 'Group created.');
      // The form is gone with the button that had the focus: the new
      // group's page takes it.
      await expectHeadingFocused(page, 'All Items');
      await expectToastsDoNotTrap(page, 'Group created.');
    } finally {
      const resp = await request.get('/api/v1/groups', {
        headers: {
          Authorization: `Bearer ${auth.accessToken}`,
          Accept: 'application/vnd.api+json',
        },
      });
      const body = (await resp.json()) as {
        data: Array<{ id: string; attributes: { slug: string } }>;
      };
      created.id = body.data.find((g) => g.attributes.slug === created.slug)?.id ?? '';
      if (created.id) await deleteGroup(request, auth, created);
    }
  });

  test('add a place, an area and an item with a photo', async ({ page, request }) => {
    const g = await useGroup(page, request);
    await page.goto(groupPath(g, 'commodities'));
    await expect(page.getByTestId('commodities-add-button')).toBeEnabled();

    // A place.
    const locations = page
      .locator('[data-slot=sidebar]')
      .getByRole('link', { name: 'Locations', exact: true });
    await tabTo(page, locations);
    await press(locations, 'Enter');
    await expect(page).toHaveURL(/\/locations$/);
    const addPlace = page.getByTestId('locations-add-button');
    await tabTo(page, addPlace);
    let dialog = await openDialog(addPlace, 'Add location');
    // Escape closes the dialog and gives the focus back to its button.
    await page.keyboard.press('Escape');
    await expect(dialog).toBeHidden();
    await expect(addPlace, `focus is on ${await describeFocus(page)}`).toBeFocused();
    dialog = await openDialog(addPlace, 'Add location');
    const placeName = dialog.getByLabel(/^Name/);
    const savePlace = dialog.getByRole('button', { name: 'Add location' });
    await tabTo(page, savePlace);
    await press(savePlace, 'Enter');
    await expect(placeName).toBeFocused();
    await expectFieldError(placeName, 'Location name is required.');
    await page.keyboard.type('Keyboard place');
    await tabTo(page, savePlace);
    await press(savePlace, 'Enter');
    await expect(dialog).toBeHidden();
    await expectToastAnnounced(page, /Location (created|added)/);
    // The first place moves Add location from the empty state to the
    // header, a new button: the page heading takes the focus.
    await expectHeadingFocused(page, 'Locations');

    // An area in it.
    const card = page.getByRole('link', { name: 'Keyboard place', exact: true });
    await tabTo(page, card);
    await press(card, 'Enter');
    await expect(page).toHaveURL(/\/locations\/[^/]+$/);
    const addArea = page.getByTestId('location-detail-add-area');
    await tabTo(page, addArea);
    dialog = await openDialog(addArea, 'Add area');
    await tabTo(page, dialog.getByLabel(/^Name/));
    await page.keyboard.type('Keyboard area');
    await page.keyboard.press('Enter');
    await expect(dialog).toBeHidden();
    await expectToastAnnounced(page, /Area (created|added)/);
    await expect(addArea, `focus is on ${await describeFocus(page)}`).toBeFocused();

    // An item with a photo.
    const addItem = page.getByTestId('sidebar-add-item');
    await tabTo(page, addItem, { backwards: true });
    dialog = await openDialog(addItem, /^(Add item|Fill with AI)/);
    const manual = dialog.getByTestId('commodity-form-ai-fill-manually');
    await tabTo(page, manual);
    await press(manual, 'Enter');
    // Fill manually is gone with Basics: the name takes the focus.
    const name = dialog.locator('#commodity-name');
    await expect(name).toBeFocused();

    const submit = dialog.getByTestId('commodity-form-submit');
    await tabTo(page, submit);
    await press(submit, 'Enter');
    await expect(name).toBeFocused();
    await expectFieldError(name, 'Name is required.');
    await page.keyboard.type('Keyboard lamp');

    const type = dialog.locator('#commodity-type');
    await tabTo(page, type);
    await press(type, 'Enter');
    const other = page.getByRole('listbox').getByRole('option', { name: /^Other$/ });
    // Typeahead: the arrow keys sometimes stop at the last visible option in
    // Chromium while the list grows on scroll.
    await page.keyboard.type('Other');
    await press(other, 'Enter');
    await expect(type).toContainText('Other');
    await expect(type).toBeFocused();

    const next = dialog.getByTestId('commodity-form-next');
    const stepLine = dialog.getByTestId('commodity-form-step');
    const filesStep = dialog.getByTestId('commodity-form-files-step');
    for (let step = 2; step <= 5 && !(await filesStep.isVisible()); step++) {
      await tabTo(page, next);
      await press(next, 'Enter');
      // Continue moves the focus to the line that names the new step, and
      // Tab goes on into the step.
      await expect(stepLine).toHaveText(new RegExp(`^Step ${step} of \\d+ — `));
      await expect(stepLine, `focus is on ${await describeFocus(page)}`).toBeFocused();
    }
    await expect(filesStep).toBeVisible();

    // The drop zone's file input takes the focus, its label shows it, and
    // Space opens the file chooser.
    await tabTo(page, filesStep.locator('input[type=file]'));
    const chooser = page.waitForEvent('filechooser');
    await page.keyboard.press('Space');
    await (await chooser).setFiles(PHOTO);
    await expect(filesStep.getByText('image.jpg', { exact: true })).toBeVisible();

    await tabTo(page, submit);
    await press(submit, 'Enter');
    const heading = page.getByTestId('commodity-detail-name');
    await expect(heading).toHaveText('Keyboard lamp', { timeout: 30_000 });
    await expect(heading).toBeFocused();
  });

  test('search, and the list says what it found', async ({ page, request }) => {
    const g = await useGroup(page, request);
    const { areaId } = await ensureLocationAndArea(request, auth, g.slug);
    for (const name of ['Alpha lamp', 'Beta lamp', 'Gamma chair']) {
      await createCommodityViaAPI(request, auth, g.slug, { name, areaId });
    }
    await page.goto(groupPath(g, 'commodities'));
    const status = page.getByTestId('commodities-results-status');
    await expect(status).toHaveText('3 items');
    await expect(status).toHaveRole('status');

    const search = page.getByTestId('commodities-search');
    await tabTo(page, search);
    await page.keyboard.type('lamp');
    await expect(status).toHaveText('2 items');
    await retype(page, 'nothing like it');
    await expect(status).toHaveText('No items match those filters');
    await retype(page, 'Gamma');
    await expect(status).toHaveText('1 item');

    // The command palette: a result that opens another page leaves the
    // focus on that page, not on the control the palette opened from.
    await page.keyboard.press('ControlOrMeta+k');
    const palette = page.getByRole('dialog', { name: 'Command palette' });
    await expect(palette).toBeVisible();
    await expect(palette.getByRole('combobox')).toBeFocused();
    await page.keyboard.type('Beta');
    const option = palette.getByRole('option', { name: /^Beta lamp/ });
    await expect(option).toBeVisible();
    for (let i = 0; i < 10 && (await option.getAttribute('aria-selected')) !== 'true'; i++) {
      await page.keyboard.press('ArrowDown');
    }
    await page.keyboard.press('Enter');
    await expect(palette).toBeHidden();
    await expect(page).toHaveURL(/\/commodities\/[0-9a-f-]{36}/);
    await expectHeadingFocused(page, 'Beta lamp');
  });

  test('bulk edit, and the list says what is selected', async ({ page, request }) => {
    const g = await useGroup(page, request);
    const { areaId } = await ensureLocationAndArea(request, auth, g.slug);
    for (const name of ['Alpha lamp', 'Beta lamp']) {
      await createCommodityViaAPI(request, auth, g.slug, { name, areaId });
    }
    await page.goto(groupPath(g, 'commodities'));
    await expect(page.getByText('Beta lamp')).toBeVisible();
    const selected = page.getByTestId('commodities-selection-status');
    await expect(selected).toHaveRole('status');
    await expect(selected).toHaveText('');

    const select = page.getByRole('checkbox', { name: 'Select Alpha lamp' });
    await tabTo(page, select);
    await press(select, 'Space');
    await expect(selected).toHaveText('1 item selected');
    await expect(select).toBeFocused();
    const selectBeta = page.getByRole('checkbox', { name: 'Select Beta lamp' });
    await tabTo(page, selectBeta);
    await press(selectBeta, 'Space');
    await expect(selected).toHaveText('2 items selected');

    const edit = page.getByTestId('commodities-bulk-edit');
    await tabTo(page, edit);
    await press(edit, 'Enter');
    const tags = page.getByRole('menuitem', { name: 'Tags…' });
    await expect(tags).toBeVisible();
    await page.keyboard.press('Escape');
    await expect(tags).toBeHidden();
    await press(edit, 'Enter');
    await expect(tags).toBeVisible();
    await page.keyboard.type('Tags');
    const dialog = await openDialog(tags, 'Edit the tags of 2 items');
    const input = dialog.getByLabel('New tag');
    await expect(input).toBeFocused();
    await page.keyboard.type('keyboard-tag');
    await page.keyboard.press('Enter');
    const apply = dialog.getByRole('button', { name: 'Apply' });
    await tabTo(page, apply);
    await press(apply, 'Enter');
    await expect(dialog).toBeHidden();
    await expectToastAnnounced(page, /2 items/);
    // The change clears the selection, and the bar with the Edit button
    // that opened the dialog goes with it: the page heading takes the
    // focus.
    await expect(selected).toHaveText('');
    await expectHeadingFocused(page, 'All Items');
  });

  test('back up and restore', async ({ page, request }) => {
    const g = await useGroup(page, request);
    await page.goto(groupPath(g, 'exports'));
    const create = page.getByTestId('exports-create-button');
    await tabTo(page, create);
    await press(create, 'Enter');
    await expect(page).toHaveURL(/\/exports\/new$/);
    // The link is gone with the page it was on: the wizard's heading takes
    // the focus, and the next Tab goes on from there.
    await expectHeadingFocused(page, 'New export');

    // Step 1 names the group, and the guide's list of what a backup holds
    // is a keyboard stop of its own.
    await expect(page.getByTestId('wizard-scope-legend')).toContainText(g.name);
    await tabTo(page, page.getByTestId('wizard-contents-link'));
    const next = page.getByTestId('wizard-next');
    await tabTo(page, next);
    await press(next, 'Enter');
    // Next goes with step 1: the step list's entry for step 2 takes the focus.
    await expect(page.getByTestId('wizard-summary-group')).toContainText(g.name);
    await expectStepFocused(page, 'Step 2 of 2 — Confirm');

    // Back and forth: Back goes with step 2 as Next went with step 1.
    const back = page.getByTestId('wizard-back');
    await tabTo(page, back);
    await press(back, 'Enter');
    await expect(page.getByTestId('wizard-scope-legend')).toBeVisible();
    await expectStepFocused(page, 'Step 1 of 2 — What to export');
    await tabTo(page, next);
    await press(next, 'Enter');
    await expectStepFocused(page, 'Step 2 of 2 — Confirm');

    await tabTo(page, page.getByTestId('wizard-summary-link'));
    const submit = page.getByTestId('wizard-submit');
    await tabTo(page, submit);
    await press(submit, 'Enter');
    await expect(page.getByTestId('page-export-detail')).toBeVisible();
    await expectHeadingFocused(page, 'Export');

    const restore = page.getByTestId('export-detail-restore');
    await expect(restore).toBeEnabled({ timeout: 30_000 });
    await tabTo(page, restore);
    await press(restore, 'Enter');
    await expect(page.getByTestId('page-export-restore')).toBeVisible();
    await expectHeadingFocused(page, 'Restore from export');

    const description = page.getByTestId('restore-description');
    await tabTo(page, description);
    await page.keyboard.type('Keyboard restore');
    const preview = page.getByTestId('restore-submit');
    await tabTo(page, preview);
    await press(preview, 'Enter');
    await expect(page).not.toHaveURL(/\/restore$/, { timeout: 15_000 });
    await expectFocusKept(page);
  });

  test('the value note opens what it leaves out', async ({ page, request }) => {
    const g = await useGroup(page, request);
    const { areaId } = await ensureLocationAndArea(request, auth, g.slug);
    await createCommodityViaAPI(request, auth, g.slug, {
      name: 'Desk lamp',
      areaId,
      originalPrice: 40,
    });
    await createCommodityViaAPI(request, auth, g.slug, {
      name: 'Old bike',
      areaId,
      status: 'sold',
      originalPrice: 300,
    });
    await createCommodityViaAPI(request, auth, g.slug, {
      name: 'Kettle',
      areaId,
      draft: true,
      originalPrice: 25,
    });
    await page.goto(groupPath(g, 'reports/analytics'));
    const note = page.getByTestId('dashboard-value-note');
    await expect(note).toHaveRole('note');

    // Each link goes with the page it is on: the page it opens takes the
    // focus on its heading, and the list says what it found.
    const inactive = page.getByTestId('dashboard-value-note-inactive');
    await tabTo(page, inactive);
    await press(inactive, 'Enter');
    await expect(page).toHaveURL(/\/commodities\?/);
    await expectHeadingFocused(page, 'All Items');
    await expect(page.getByTestId('commodities-results-status')).toHaveText('1 item');

    await page.goBack();
    const drafts = page.getByTestId('dashboard-value-note-drafts');
    await tabTo(page, drafts);
    await press(drafts, 'Enter');
    await expect(page).toHaveURL(/\/inbox\?reason=item_draft$/);
    await expectHeadingFocused(page, /\S/);
  });

  test('account settings', async ({ page }) => {
    await page.goto('/profile/edit');
    const name = page.getByTestId('profile-name-input');
    await tabTo(page, name);
    const original = await name.inputValue();
    try {
      await retype(page, 'Keyboard Administrator');
      const save = page.getByTestId('profile-save');
      await tabTo(page, save);
      await press(save, 'Enter');
      await expect(page.getByTestId('profile-save-success')).toBeVisible();
      await expectToastAnnounced(page, 'Profile saved.');
      // Save locked itself while the request ran and has the focus again.
      await expect(save, `focus is on ${await describeFocus(page)}`).toBeFocused();
      await expectToastsDoNotTrap(page, 'Profile saved.');
    } finally {
      await tabTo(page, name, { backwards: true });
      await retype(page, original);
      const save = page.getByTestId('profile-save');
      await tabTo(page, save);
      await press(save, 'Enter');
      await expect(page.getByTestId('profile-save-success')).toBeVisible();
    }
  });

  test('a toast after saving an item does not trap Tab', async ({ page, request }) => {
    const g = await useGroup(page, request);
    const { areaId } = await ensureLocationAndArea(request, auth, g.slug);
    const item = await createCommodityViaAPI(request, auth, g.slug, {
      name: 'Desk lamp',
      areaId,
    });
    await page.goto(groupPath(g, `commodities/${item.id}`));
    const edit = page.getByTestId('commodity-detail-edit');
    await tabTo(page, edit);
    await press(edit, 'Enter');
    // The form replaces the page and the Edit button: the name has the focus.
    const name = page.locator('#edit-name');
    await expect(name, `focus is on ${await describeFocus(page)}`).toBeFocused();
    await page.keyboard.press('End');
    await page.keyboard.type(' 2');
    const save = page.getByTestId('commodity-edit-save');
    await tabTo(page, save);
    await press(save, 'Enter');
    await expect(edit).toBeFocused();
    await expectToastAnnounced(page, 'Item saved.');
    await expectToastsDoNotTrap(page, 'Item saved.');
  });
});

test.describe('keyboard-only walk: the app shell', () => {
  test.beforeEach(async ({ page }) => {
    await page.mouse.move(0, 0);
  });

  test('the skip link is the first Tab stop and leads past the shell', async ({
    page,
    request,
  }) => {
    const g = await resolveActiveGroup(request, await extractApiAuth(page));
    await page.goto(`/g/${encodeURIComponent(g.slug)}/commodities`);
    await expect(page.getByTestId('commodities-search')).toBeVisible();
    const skip = page.getByRole('link', { name: 'Skip to main content' });
    // Above the top edge of the screen until it has the focus.
    const hidden = await skip.boundingBox();
    expect(hidden!.y + hidden!.height).toBeLessThanOrEqual(0);

    await page.keyboard.press(tabKey(page));
    await expect(skip, `focus is on ${await describeFocus(page)}`).toBeFocused();
    await expectFocusVisible(skip);
    // A small button in the top left corner, inside the screen.
    const shown = await skip.boundingBox();
    expect(shown!.x).toBeGreaterThanOrEqual(0);
    expect(shown!.x).toBeLessThan(24);
    expect(shown!.y).toBeGreaterThanOrEqual(0);
    expect(shown!.y + shown!.height).toBeLessThan(64);

    await press(skip, 'Enter');
    const main = page.locator('#main-content');
    await expect(main, `focus is on ${await describeFocus(page)}`).toBeFocused();
    expect(new URL(page.url()).hash).toBe('');
    await expect.poll(async () => (await skip.boundingBox())!.y < 0).toBe(true);
    // The next Tab goes to the page, past every control of the sidebar and
    // the top bar.
    await page.keyboard.press(tabKey(page));
    const inPage = await main.evaluate(
      (el) => el !== document.activeElement && el.contains(document.activeElement),
    );
    expect(inPage, `focus is on ${await describeFocus(page)}`).toBe(true);
  });

  test('a page opened from the sidebar or its menus focuses its heading', async ({
    page,
    request,
  }) => {
    const g = await resolveActiveGroup(request, await extractApiAuth(page));
    await page.goto(`/g/${encodeURIComponent(g.slug)}/commodities`);
    await expect(page.getByTestId('commodities-search')).toBeVisible();

    const locations = page
      .locator('[data-slot=sidebar]')
      .getByRole('link', { name: 'Locations', exact: true });
    await tabTo(page, locations);
    await press(locations, 'Enter');
    await expect(page).toHaveURL(/\/locations$/);
    // The focus leaves the link for the heading, which a screen reader reads
    // with the page's name, as the tab's title has it.
    await expectHeadingFocused(page, 'Locations');
    await expect(page.locator('main h1').first()).toHaveAccessibleName('Locations');
    await expect(page).toHaveTitle(/^Locations/);

    // A page chosen from the account menu: the menu gives the focus back to
    // its button as it closes, and the new page's heading takes it.
    const account = page.getByTestId('user-menu');
    await tabTo(page, account, { backwards: true });
    await press(account, 'Enter');
    const preferences = page.getByRole('menuitem', { name: 'Preferences' });
    await expect(preferences).toBeVisible();
    await page.keyboard.type('Pref');
    await press(preferences, 'Enter');
    await expect(page).toHaveURL(/\/settings/);
    await expect(page.getByRole('menu')).toHaveCount(0);
    await expectHeadingFocused(page, /\S/);
  });

  test('a focused toast stays until the focus leaves, and Escape dismisses it', async ({
    page,
  }) => {
    await page.goto('/profile/edit');
    const save = page.getByTestId('profile-save');
    await tabTo(page, save);
    await press(save, 'Enter');
    await expectToastAnnounced(page, 'Profile saved.');
    const item = toastList(page)
      .locator('[data-sonner-toast]')
      .filter({ hasText: 'Profile saved.' });
    await tabToToast(page, item);
    // Sonner's default duration is 4 seconds.
    await page.waitForTimeout(6_000);
    await expect(item).toBeFocused();
    await page.keyboard.press(tabKey(page));
    await expect(item).not.toBeFocused();
    // Once the focus has left, the time the toast had left runs out.
    await expect(item).toHaveCount(0, { timeout: 8_000 });

    await tabTo(page, save);
    await press(save, 'Enter');
    await expect(item).toBeVisible();
    const before = await tabToToast(page, item);
    await press(item, 'Escape');
    // Dismissed at once, long before its time runs out, and the focus goes
    // back to the control before it.
    await expect(item).toHaveCount(0, { timeout: 1_500 });
    await expect.poll(() => describeFocus(page)).toBe(before);
  });
});

base.describe('keyboard-only walk: the back office shell', () => {
  base('the skip link and a section link lead into the page', async ({ page }) => {
    await loginAsOperator(page);
    // A fresh load, so that the first Tab starts at the top of the document.
    await page.goto('/admin/tenants');
    await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
    await page.mouse.move(600, 400);
    const skip = page.getByRole('link', { name: 'Skip to main content' });
    await page.keyboard.press(tabKey(page));
    await expect(skip, `focus is on ${await describeFocus(page)}`).toBeFocused();
    await expectFocusVisible(skip);
    await press(skip, 'Enter');
    await expect(page.locator('#main-content')).toBeFocused();

    // The section links stay on the screen as the page under them changes:
    // the new page's heading takes the focus.
    const groups = page.getByRole('navigation', { name: 'Admin' }).getByRole('link', {
      name: 'Groups',
      exact: true,
    });
    await tabTo(page, groups);
    await press(groups, 'Enter');
    await expect(page).toHaveURL(/\/admin\/groups$/);
    await expectHeadingFocused(page, /\S/);
  });
});

test.describe('keyboard-only walk on a phone', () => {
  // Below 768 px the sidebar is a sheet that the top bar's menu button opens.
  test.use({ viewport: { width: 390, height: 844 } });

  test.beforeEach(async ({ page }) => {
    await page.mouse.move(0, 0);
  });

  test('the menu gives the focus back, or to the page it opens', async ({ page, request }) => {
    const g = await resolveActiveGroup(request, await extractApiAuth(page));
    await page.goto(`/g/${encodeURIComponent(g.slug)}/commodities`);
    await expect(page.getByTestId('commodities-search')).toBeVisible();
    const menuButton = page.locator('[data-slot="sidebar-trigger"]').first();
    const menu = page.locator('[data-slot="sidebar"][data-mobile="true"]');

    // Closed with Escape, the menu gives the focus back to its button.
    await tabTo(page, menuButton);
    await press(menuButton, 'Enter');
    await expect(menu).toBeVisible();
    await expect
      .poll(() => menu.evaluate((d) => d.contains(document.activeElement)), {
        message: 'the focus moves into the menu',
      })
      .toBe(true);
    await page.keyboard.press('Escape');
    await expect(menu).toBeHidden();
    await expect(menuButton, `focus is on ${await describeFocus(page)}`).toBeFocused();

    // A link to another page closes the menu, and that page's heading takes
    // the focus, as after a command palette result.
    await press(menuButton, 'Enter');
    await expect(menu).toBeVisible();
    const locations = menu.locator('a[data-nav-id="locations"]');
    await tabTo(page, locations);
    await press(locations, 'Enter');
    await expect(page).toHaveURL(/\/locations$/);
    await expect(menu).toBeHidden();
    await expectHeadingFocused(page, /\S/);
  });
});
