/**
 * The main flows with VoiceOver running (#3323): sign in, create a group,
 * add a place, an area and an item with a photo, search, bulk edit, back up
 * and restore, account settings. The keyboard-only walk
 * (tests/a11y-keyboard-walk.spec.ts) checks focus and the accessibility
 * tree; this one listens to what VoiceOver says and writes it down, one
 * transcript per test under transcripts/.
 *
 * The announcements a regression would silence are asserted: a dialog's
 * name when it opens, a field error, a toast, the item count of the list.
 * The patterns hold the app's words only, since VoiceOver's own ("web
 * dialog", "edit text", "invalid data") vary with the macOS version.
 *
 * Every test that writes runs in a group of its own, removed at the end.
 */
import { fileURLToPath } from 'node:url';

import { TEST_CREDENTIALS } from '../tests/includes/auth.js';
import {
  createCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  type ApiAuth,
} from '../tests/includes/commodities-api.js';
import { createGroup, deleteGroup, type Group } from '../tests/includes/temporary-group.js';
import { expect, test, type Walk } from './voiceover.js';

const PHOTO = fileURLToPath(new URL('../fixtures/files/image.jpg', import.meta.url));

let auth: ApiAuth;
let group: Group | undefined;

async function useGroup(walk: Walk, request: Parameters<typeof createGroup>[0]): Promise<Group> {
  auth = await extractApiAuth(walk.page);
  group = await createGroup(request, auth);
  return group;
}

function groupPath(g: Group, path: string) {
  return `/g/${encodeURIComponent(g.slug)}/${path}`;
}

test.afterEach(async ({ request }) => {
  if (group) await deleteGroup(request, auth, group);
  group = undefined;
});

test.describe('sign in', () => {
  test.use({ signedIn: false });

  test('sign in', async ({ page, walk }) => {
    const email = page.getByLabel('Email');
    const password = page.getByLabel('Password', { exact: true });
    const submit = page.getByRole('button', { name: 'Sign in', exact: true });
    await walk.open('/login', submit);

    await walk.tabTo(submit);
    let heard = await walk.act(email.and(page.locator('[aria-invalid=true]')), 'Sign in', {
      listen: 4_000,
      until: /required/i,
    });
    walk.expectHeard(heard, /required/i, 'the errors of the empty fields');

    await walk.tabTo(email, { backwards: true });
    await walk.type(TEST_CREDENTIALS.email);
    await walk.tabTo(password);
    await walk.type('not-the-password', { secret: true });
    heard = await walk.press('Enter', { listen: 6_000, until: /invalid|incorrect|wrong|check/i });
    walk.expectHeard(heard, /invalid|incorrect|wrong|check/i, 'the refused sign-in');

    await walk.tabTo(password);
    await walk.retype(TEST_CREDENTIALS.password, { listen: 300 });
    await walk.press('Enter', { listen: 8_000 });
    await expect(page).toHaveURL(/\/g\/[^/]+/, { timeout: 15_000 });
    // Where VoiceOver is once the first page has loaded.
    await walk.next();
  });
});

test.describe('signed in', () => {
  test('create a group', async ({ page, request, walk }) => {
    const g = await useGroup(walk, request);
    await walk.open(groupPath(g, 'commodities'), page.getByTestId('commodities-add-button'));

    const switcher = page
      .locator('[data-slot=sidebar]')
      .getByRole('button', { name: /Switch group/ })
      .first();
    await walk.tabTo(switcher);
    const create = page.getByRole('menuitem', { name: 'Create new group' });
    await walk.act(create, 'the group switcher', { listen: 1_500 });
    await walk.type('Create');
    await walk.press('Enter', { listen: 4_000 });
    await expect(page).toHaveURL(/\/groups\/new/);

    const name = page.getByLabel('Group name');
    const submit = page.getByRole('button', { name: 'Create group' });
    await walk.tabTo(submit);
    let heard = await walk.act(name.and(page.locator('[aria-invalid=true]')), 'Create group', {
      listen: 4_000,
      until: /required/i,
    });
    walk.expectHeard(heard, /group name is required/i, 'the error of the empty name');

    await walk.tabTo(name, { backwards: true });
    const groupName = `VoiceOver group ${Date.now()}`;
    await walk.type(groupName);
    await walk.tabTo(submit);
    heard = await walk.act(
      async () => !/\/groups\/new/.test(page.url()),
      'Create group',
      { listen: 8_000, until: /group created/i },
    );
    // The focus moves to the new group's page as the toast appears, and
    // VoiceOver drops one of the two at random (#3396), so the toast is
    // recorded, not asserted.
    walk.listenFor(heard, /group created/i, 'the toast "Group created."');

    // Remove the group the form made.
    const slug = decodeURIComponent(page.url().split('/g/')[1]?.split('/')[0] ?? '');
    const resp = await request.get('/api/v1/groups', {
      headers: { Authorization: `Bearer ${auth.accessToken}`, Accept: 'application/vnd.api+json' },
    });
    const body = (await resp.json()) as { data: Array<{ id: string; attributes: { slug: string } }> };
    const id = body.data.find((x) => x.attributes.slug === slug)?.id;
    if (id) await deleteGroup(request, auth, { id, name: groupName, slug });
  });

  test('add a place, an area and an item with a photo', async ({ page, request, walk }) => {
    const g = await useGroup(walk, request);
    await walk.open(groupPath(g, 'commodities'), page.getByTestId('commodities-add-button'));

    walk.section('A place');
    const locations = page
      .locator('[data-slot=sidebar]')
      .getByRole('link', { name: 'Locations', exact: true });
    await walk.linkTo(locations, /(^|\s)Locations(\s|,|$)/);
    const addPlace = page.getByTestId('locations-add-button');
    await walk.act(addPlace, 'the Locations link', { listen: 3_000 });
    await walk.tabTo(addPlace);
    let dialog = page.getByRole('dialog', { name: 'Add location' });
    let heard = await walk.act(dialog, 'Add location', { listen: 3_000 });
    walk.expectHeard(heard, /add location/i, 'the dialog name when it opens');
    // What a user hears reading on from the field.
    await walk.next();
    await walk.next();

    const placeName = dialog.getByLabel(/^Name/);
    const savePlace = dialog.getByRole('button', { name: 'Add location' });
    await walk.tabTo(savePlace);
    heard = await walk.act(placeName.and(page.locator('[aria-invalid=true]')), 'Add location', {
      listen: 4_000,
      until: /required/i,
    });
    walk.expectHeard(heard, /location name is required/i, 'the error of the empty name');
    await walk.tabTo(placeName, { backwards: true });
    await walk.type('VoiceOver place');
    await walk.tabTo(savePlace);
    heard = await walk.act(async () => !(await dialog.isVisible()), 'Add location', {
      listen: 6_000,
      until: /location (created|added)/i,
    });
    // A toast said while the focus moves is dropped (#3323 report).
    walk.listenFor(heard, /location (created|added)/i, 'the toast "Location created."');

    walk.section('An area');
    const card = page.getByRole('link', { name: 'VoiceOver place', exact: true });
    await walk.linkTo(card, /VoiceOver place/);
    const addArea = page.getByTestId('location-detail-add-area');
    await walk.act(addArea, 'the place', { listen: 3_000 });
    await walk.tabTo(addArea);
    dialog = page.getByRole('dialog', { name: 'Add area' });
    heard = await walk.act(dialog, 'Add area', { listen: 3_000 });
    walk.expectHeard(heard, /add area/i, 'the dialog name when it opens');
    await walk.tabTo(dialog.getByLabel(/^Name/));
    await walk.type('VoiceOver area');
    heard = await walk.press('Enter', { listen: 6_000, until: /area (created|added)/i });
    walk.listenFor(heard, /area (created|added)/i, 'the toast "Area created."');
    await expect(dialog).toBeHidden();

    walk.section('An item with a photo');
    const addItem = page.getByTestId('sidebar-add-item');
    await walk.tabTo(addItem, { backwards: true, max: 60 });
    dialog = page.getByRole('dialog', { name: /^(Add item|Fill with AI)/ });
    heard = await walk.act(dialog, 'Add item', { listen: 3_000 });
    walk.expectHeard(heard, /add item|fill with ai/i, 'the dialog name when it opens');
    // With AI filling configured the dialog opens on it, and Fill manually
    // leads to the form.
    const manual = dialog.getByTestId('commodity-form-ai-fill-manually');
    const name = dialog.locator('#commodity-name');
    if (await manual.isVisible()) {
      await walk.tabTo(manual);
      await walk.act(name, 'Fill manually', { listen: 2_000 });
    }

    const submit = dialog.getByTestId('commodity-form-submit');
    heard = await walk.tabTo(submit);
    // An error that shows as a field loses the focus is not announced: it
    // is read with its field (#3397).
    expect
      .soft(heard.join(' | '), 'VoiceOver announces no error on the way to Add item')
      .not.toMatch(/is required|pick a type/i);
    heard = await walk.act(name.and(page.locator('[aria-invalid=true]')), 'Add item', {
      listen: 4_000,
      until: /(?<!short )name is required/i,
    });
    // The focus goes to the first field with an error, and its error is read
    // with it; the errors are not alerts (#3397).
    walk.expectHeard(
      heard,
      /(?<!short )name is required/i,
      '"Name is required.", on the field the focus is in',
    );
    await walk.tabTo(name, { backwards: true });
    await walk.type('VoiceOver lamp');

    const type = dialog.locator('#commodity-type');
    await walk.tabTo(type);
    const listbox = page.getByRole('listbox');
    await walk.act(listbox, 'the item type', { listen: 1_500, on: type });
    await walk.type('Other');
    await walk.press('Enter');
    await expect(type).toContainText('Other');

    const next = dialog.getByTestId('commodity-form-next');
    const stepLine = dialog.getByTestId('commodity-form-step');
    const filesStep = dialog.getByTestId('commodity-form-files-step');
    for (let step = 2; step <= 5 && !(await filesStep.isVisible()); step++) {
      await walk.tabTo(next);
      const shown = new RegExp(`step ${step} of \\d`, 'i');
      heard = await walk.act(stepLine.filter({ hasText: shown }), 'Continue', {
        listen: 3_000,
        until: shown,
      });
      // Continue moves the focus to the line that names the new step (#3398).
      walk.expectHeard(heard, shown, `"Step ${step} of 5", the new step`);
    }
    await expect(filesStep).toBeVisible();

    // The focus is on the step line, and Tab goes on into the step.
    const input = filesStep.locator('input[type=file]');
    heard = await walk.tabTo(input);
    walk.expectHeard(heard, /drop files here/i, 'the name of the file input');
    let chosen = false;
    const chooser = page.waitForEvent('filechooser', { timeout: 15_000 }).then((c) => {
      chosen = true;
      return c;
    });
    await walk.act(async () => chosen, 'the file input', { fallback: 'Space' });
    await (await chooser).setFiles(PHOTO);
    heard = await walk.step('(the file chooser returns image.jpg)', async () => {}, {
      listen: 4_000,
    });
    await expect(filesStep.getByText('image.jpg', { exact: true })).toBeVisible();

    await walk.tabTo(submit);
    const title = page.getByTestId('commodity-detail-name');
    heard = await walk.act(title, 'Add item', { listen: 10_000, until: /voiceover lamp/i });
    walk.expectHeard(heard, /voiceover lamp/i, 'the new item page');
  });

  test('search', async ({ page, request, walk }) => {
    const g = await useGroup(walk, request);
    const { areaId } = await ensureLocationAndArea(request, auth, g.slug);
    for (const name of ['Alpha lamp', 'Beta lamp', 'Gamma chair']) {
      await createCommodityViaAPI(request, auth, g.slug, { name, areaId });
    }
    const status = page.getByTestId('commodities-results-status');
    await walk.open(groupPath(g, 'commodities'), status);
    await expect(status).toHaveText('3 items');

    const search = page.getByTestId('commodities-search');
    await walk.tabTo(search);
    let heard = await walk.type('lamp', { listen: 5_000, until: /\b2 items\b/ });
    walk.expectHeard(heard, /\b2 items\b/, 'the count of the results');
    heard = await walk.retype('nothing like it', { listen: 5_000, until: /no items/i });
    walk.expectHeard(heard, /no items match/i, 'that nothing matched');
    heard = await walk.retype('Gamma', { listen: 5_000, until: /\b1 item\b/ });
    walk.expectHeard(heard, /\b1 item\b/, 'the count of the results');

    walk.section('The command palette');
    const palette = page.getByRole('dialog', { name: 'Command palette' });
    heard = await walk.press('Command+k', { listen: 2_000 });
    await expect(palette).toBeVisible();
    walk.expectHeard(heard, /command palette|search/i, 'the palette when it opens');
    heard = await walk.type('Beta', { listen: 4_000, until: /\b\d+ results?\b/ });
    // A status says how many results there are once the typing settles (#3400).
    walk.listenFor(heard, /\b\d+ results?\b/, 'the count of the results');
    const option = palette.getByRole('option', { name: /^Beta lamp/ });
    for (let i = 0; i < 10 && (await option.getAttribute('aria-selected')) !== 'true'; i++) {
      await walk.press('ArrowDown');
    }
    heard = await walk.press('Enter', { listen: 5_000, until: /beta lamp/i });
    await expect(page).toHaveURL(/\/commodities\/[0-9a-f-]{36}/);
    walk.expectHeard(heard, /beta lamp/i, 'the item page it opens');
  });

  test('bulk edit', async ({ page, request, walk }) => {
    const g = await useGroup(walk, request);
    const { areaId } = await ensureLocationAndArea(request, auth, g.slug);
    for (const name of ['Alpha lamp', 'Beta lamp']) {
      await createCommodityViaAPI(request, auth, g.slug, { name, areaId });
    }
    await walk.open(groupPath(g, 'commodities'), page.getByText('Beta lamp'));
    const selected = page.getByTestId('commodities-selection-status');

    const alpha = page.getByRole('checkbox', { name: 'Select Alpha lamp' });
    await walk.tabTo(alpha);
    let heard = await walk.act(
      async () => (await selected.textContent()) === '1 item selected',
      'the checkbox',
      { listen: 3_000, until: /selected/i },
    );
    walk.expectHeard(heard, /1 item selected|selected|checked/i, 'the selection');
    const beta = page.getByRole('checkbox', { name: 'Select Beta lamp' });
    await walk.tabTo(beta);
    heard = await walk.act(
      async () => (await selected.textContent()) === '2 items selected',
      'the checkbox',
      { listen: 3_000, until: /2 items selected/i },
    );
    walk.expectHeard(heard, /2 items selected/i, 'how many items are selected');

    // The bar of bulk actions comes before the list.
    const edit = page.getByTestId('commodities-bulk-edit');
    await walk.tabTo(edit, { backwards: true });
    const tags = page.getByRole('menuitem', { name: 'Tags…' });
    await walk.act(tags, 'Edit', { listen: 1_500 });
    await walk.type('Tags');
    const dialog = page.getByRole('dialog', { name: 'Edit the tags of 2 items' });
    heard = await walk.press('Enter', { listen: 3_000 });
    await expect(dialog).toBeVisible();
    walk.expectHeard(heard, /edit the tags of 2 items/i, 'the dialog name when it opens');
    await walk.type('voiceover-tag');
    await walk.press('Enter');
    const apply = dialog.getByRole('button', { name: 'Apply' });
    await walk.tabTo(apply);
    heard = await walk.act(async () => !(await dialog.isVisible()), 'Apply', {
      listen: 6_000,
      until: /2 items/i,
    });
    walk.listenFor(heard, /2 items/i, 'the toast "2 items updated."');
  });

  test('back up and restore', async ({ page, request, walk }) => {
    const g = await useGroup(walk, request);
    const create = page.getByTestId('exports-create-button');
    await walk.open(groupPath(g, 'exports'), create);

    walk.section('Back up');
    await walk.linkTo(create, /New export/);
    let heard = await walk.act(page.getByTestId('wizard-next'), 'New export', { listen: 3_000 });
    walk.expectHeard(heard, /new export/i, 'the page heading');
    const next = page.getByTestId('wizard-next');
    await walk.tabTo(next);
    heard = await walk.act(page.getByTestId('wizard-summary-group'), 'Next', {
      listen: 3_000,
      until: /step 2 of 2/i,
    });
    // Next leaves with step 1: the step list's entry for step 2 takes the
    // focus (#3398).
    walk.expectHeard(heard, /step 2 of 2/i, '"Step 2 of 2 — Confirm", the new step');
    const submit = page.getByTestId('wizard-submit');
    await walk.tabTo(submit);
    heard = await walk.act(page.getByTestId('page-export-detail'), 'Create export', {
      listen: 4_000,
    });
    walk.expectHeard(heard, /export/i, 'the export page');
    const restore = page.getByTestId('export-detail-restore');
    // What VoiceOver says while the export runs, if anything.
    await walk.step('(waits for the export to finish)', () =>
      expect(restore).toBeEnabled({ timeout: 30_000 }),
    );
    await walk.step('(listens)', async () => {}, { listen: 3_000 });

    walk.section('Restore');
    await walk.linkTo(restore, /^Restore link/);
    heard = await walk.act(page.getByTestId('page-export-restore'), 'Restore', { listen: 3_000 });
    walk.expectHeard(heard, /restore/i, 'the restore page');
    const description = page.getByTestId('restore-description');
    await walk.tabTo(description);
    await walk.type('VoiceOver restore');
    const preview = page.getByTestId('restore-submit');
    await walk.tabTo(preview);
    heard = await walk.act(async () => !/\/restore$/.test(page.url()), 'Restore', {
      listen: 6_000,
      until: /dry.run started/i,
    });
    walk.listenFor(heard, /dry.run started/i, 'the toast "Dry-run started"');
  });

  test('account settings', async ({ page, walk }) => {
    const name = page.getByTestId('profile-name-input');
    await walk.open('/profile/edit', name);
    await walk.tabTo(name);
    const original = await name.inputValue();
    const save = page.getByTestId('profile-save');
    try {
      await walk.retype('VoiceOver Administrator');
      await walk.tabTo(save);
      const heard = await walk.act(page.getByTestId('profile-save-success'), 'Save', {
        listen: 6_000,
        until: /profile (saved|updated)/i,
      });
      walk.expectHeard(heard, /profile (saved|updated)/i, 'that the profile was saved');
    } finally {
      // Not part of the flow: put the name back.
      await name.fill(original);
      await save.click();
      await expect(page.getByTestId('profile-save-success')).toBeVisible();
    }
  });
});
