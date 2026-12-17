/**
 * Change status (#3299). Quick view and full details keep the current
 * status in the pill and group every status change under one Change status
 * menu, so the location, warranty and identification come before six
 * status buttons. Checked on a phone and a desktop, with and without a
 * cover photo, for an item in use and items in an end status; by mouse,
 * touch and keyboard.
 */
import * as fs from 'node:fs';
import * as path from 'node:path';

import { expect, type APIRequestContext, type Locator, type Page } from '@playwright/test';

import { test } from '../fixtures/app-fixture.js';
import {
  createCommodityViaAPI,
  deleteCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  resolveActiveGroup,
  type ApiAuth,
  type CreateCommodityParams,
} from './includes/commodities-api.js';

const TRANSITIONS = ['Sold', 'Lost', 'Disposed', 'Written Off', 'Donated', 'Stolen'];
const VIEWPORTS = [
  { width: 390, height: 844 },
  { width: 1280, height: 900 },
] as const;

// The element lies inside the window without scrolling, once a sheet or
// menu has finished sliding in.
async function expectOnScreen(page: Page, element: Locator) {
  await expect(element).toBeVisible();
  const { width, height } = page.viewportSize()!;
  await expect
    .poll(async () => {
      const box = (await element.boundingBox())!;
      return box.x >= 0 && box.x + box.width <= width + 0.5 && box.y + box.height <= height + 0.5;
    })
    .toBe(true);
}

test.describe('Change status (#3299)', () => {
  let auth: ApiAuth;
  let slug: string;
  let groupCurrency: string;
  let areaId: string;
  let run: string;
  const commodityIds: string[] = [];

  test.beforeEach(async ({ page, request }) => {
    auth = await extractApiAuth(page);
    const group = await resolveActiveGroup(request, auth);
    slug = group.slug;
    groupCurrency = group.groupCurrency;
    ({ areaId } = await ensureLocationAndArea(request, auth, slug));
    run = `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
  });

  test.afterEach(async ({ request }) => {
    for (const id of commodityIds.splice(0)) {
      await deleteCommodityViaAPI(request, auth, slug, id).catch(() => {});
    }
  });

  const base = () => `/api/v1/g/${encodeURIComponent(slug)}`;
  const headers = () => ({
    Accept: 'application/vnd.api+json',
    Authorization: `Bearer ${auth.accessToken}`,
    'X-CSRF-Token': auth.csrfToken,
  });

  async function create(
    request: APIRequestContext,
    params: Omit<CreateCommodityParams, 'areaId'>,
    cover = false,
  ): Promise<string> {
    const { id } = await createCommodityViaAPI(
      request,
      auth,
      slug,
      {
        areaId,
        shortName: 'Scale',
        warrantyExpiresAt: '2030-01-31',
        serialNumber: `SN-${run}`,
        brand: 'Acme',
        model: 'K1',
        ...params,
      },
      groupCurrency,
    );
    commodityIds.push(id);
    if (cover) {
      const file = {
        name: `scale-${run}.jpg`,
        mimeType: 'image/jpeg',
        buffer: fs.readFileSync(path.join('fixtures', 'files', 'image.jpg')),
      };
      const upload = await request.post(`${base()}/uploads/file`, {
        headers: headers(),
        multipart: { file },
      });
      expect(upload.status(), await upload.text()).toBe(201);
      const fileId = (await upload.json()).id as string;
      const link = await request.post(`${base()}/files/${fileId}/links`, {
        headers: { ...headers(), 'Content-Type': 'application/vnd.api+json' },
        data: { data: { type: 'file-links', attributes: { entity_type: 'commodity', entity_id: id } } },
      });
      expect(link.status(), await link.text()).toBeLessThan(300);
    }
    return id;
  }

  const itemHref = (id: string) => `/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(id)}`;

  async function openQuickView(page: Page, name: string, hidden = false) {
    await page.goto(`/g/${encodeURIComponent(slug)}/commodities?q=${encodeURIComponent(name)}&view=compact`);
    if (hidden) await page.getByTestId('commodities-show-hidden').click();
    await page.getByTestId('commodity-card-link').first().click();
    await expect(page.getByTestId('commodity-detail-sheet')).toBeVisible();
  }

  // The status shows in the pill, the six changes wait in the menu, and the
  // details come before any of them.
  async function checkInUse(page: Page, scope: Locator, press: (target: Locator) => Promise<void>) {
    const trigger = scope.getByTestId('commodity-detail-change-status');
    await expect(scope.getByTestId('commodity-detail-status-pill')).toHaveText('In Use');
    await expectOnScreen(page, trigger);
    await expect(trigger).toHaveText('Change status');
    await expect(page.locator('[data-testid^="commodity-detail-transition-"]')).toHaveCount(0);
    await expect(scope.getByTestId('commodity-detail-terminal-status')).toHaveCount(0);

    await press(trigger);
    const menu = page.getByTestId('commodity-detail-change-status-menu');
    await expect(menu).toContainText('Current status: In Use');
    await expect(menu.getByRole('menuitem')).toHaveText(TRANSITIONS);
    await expectOnScreen(page, menu);
    await page.keyboard.press('Escape');
    await expect(menu).toHaveCount(0);
    await expect(trigger).toBeFocused();
  }

  for (const viewport of VIEWPORTS) {
    const phone = viewport.width < 600;
    test.describe(`at ${viewport.width} px`, () => {
    // A phone is used by touch, a desktop by mouse.
    test.use({ viewport, hasTouch: phone });
    const press = (target: Locator) => (phone ? target.tap() : target.click());

    for (const cover of [false, true]) {
      const label = `${viewport.width} px ${cover ? 'with' : 'without'} a cover`;

      test(`keeps an item in use readable at ${label}`, async ({ page, request }) => {
        const name = `Kitchen scale ${run}`;
        const id = await create(request, { name }, cover);
        await page.goto(itemHref(id));
        const detail = page.getByTestId('page-commodity-detail');
        await checkInUse(page, detail, press);
        await expectOnScreen(page, detail.getByTestId('commodity-detail-edit'));
        if (!cover) await expectOnScreen(page, detail.getByTestId('commodity-detail-location'));
        if (cover) await expect(detail.getByTestId('commodity-detail-cover')).toBeVisible();

        await openQuickView(page, name);
        const sheet = page.getByTestId('commodity-detail-sheet');
        await checkInUse(page, sheet, press);
        // Quick view shows the location on its first screen.
        await expectOnScreen(page, sheet.getByTestId('commodity-detail-location'));
      });

      test(`records and reverts an end status at ${label}`, async ({ page, request }) => {
        const name = `Road bike ${run}`;
        const id = await create(request, { name }, cover);
        await page.goto(itemHref(id));
        const detail = page.getByTestId('page-commodity-detail');
        const trigger = detail.getByTestId('commodity-detail-change-status');

        // Sold asks for the sale price before it saves.
        await press(trigger);
        await press(page.getByTestId('commodity-detail-transition-sold'));
        const dialog = page.getByTestId('status-transition-dialog');
        await expect(dialog.getByRole('heading', { name: 'Mark as Sold' })).toBeVisible();
        await expect(dialog.getByTestId('status-transition-date')).toBeFocused();
        await dialog.getByTestId('status-transition-confirm').click();
        await expect(dialog).toContainText('Sale price is required when marking as sold.');
        await dialog.getByTestId('status-transition-sale-price').fill('150');
        await dialog.getByTestId('status-transition-note').fill(`Sold to Bob ${run}`);
        await dialog.getByTestId('status-transition-confirm').click();
        await expect(dialog).toBeHidden();

        const card = detail.getByTestId('commodity-detail-terminal-status');
        await expect(detail.getByTestId('commodity-detail-status-pill')).toHaveText('Sold');
        await expect(card.getByTestId('commodity-detail-terminal-status-label')).toHaveText('Sold');
        await expect(card.getByTestId('commodity-detail-terminal-status-sale-price')).toContainText('150');
        await expect(card.getByTestId('commodity-detail-terminal-status-note')).toHaveText(`Sold to Bob ${run}`);
        await expect(card.getByRole('button')).toHaveCount(0);

        // Quick view offers the same way back.
        await openQuickView(page, name, true);
        const sheet = page.getByTestId('commodity-detail-sheet');
        await expect(sheet.getByTestId('commodity-detail-status-pill')).toHaveText('Sold');
        await expect(sheet.getByTestId('commodity-detail-terminal-status-label')).toHaveText('Sold');
        await press(sheet.getByTestId('commodity-detail-change-status'));
        const menu = page.getByTestId('commodity-detail-change-status-menu');
        await expect(menu).toContainText('Current status: Sold');
        await expect(menu.getByRole('menuitem')).toHaveText(['Revert to In Use']);

        // Revert asks first; cancelling keeps the status.
        await press(menu.getByTestId('commodity-detail-revert-status'));
        const confirm = page.getByTestId('confirm-dialog');
        await expect(confirm).toContainText('Revert to In Use?');
        await press(confirm.getByTestId('confirm-cancel'));
        await expect(confirm).toHaveCount(0);
        await expect(sheet.getByTestId('commodity-detail-status-pill')).toHaveText('Sold');

        await press(sheet.getByTestId('commodity-detail-change-status'));
        await press(page.getByTestId('commodity-detail-revert-status'));
        await press(page.getByTestId('confirm-accept'));
        await expect(sheet.getByTestId('commodity-detail-status-pill')).toHaveText('In Use');
        await expect(sheet.getByTestId('commodity-detail-terminal-status')).toHaveCount(0);
      });
    }
    });
  }

  test('changes the status by keyboard and keeps the draft action apart', async ({ page, request }) => {
    const name = `Desk lamp ${run}`;
    const id = await create(request, { name, draft: true });
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto(itemHref(id));
    const detail = page.getByTestId('page-commodity-detail');

    // The draft keeps its own bar, apart from the status control.
    const mark = detail.getByTestId('commodity-review-mark');
    const trigger = detail.getByTestId('commodity-detail-change-status');
    await expect(mark).toBeVisible();
    await expect(trigger).toBeVisible();
    await expect(detail.getByTestId('commodity-review-bar')).not.toContainText('Change status');

    await trigger.focus();
    await page.keyboard.press('Enter');
    const sold = page.getByTestId('commodity-detail-transition-sold');
    await expect(sold).toBeFocused();
    for (const status of ['lost', 'disposed', 'written_off', 'donated', 'stolen']) {
      await page.keyboard.press('ArrowDown');
      await expect(page.getByTestId(`commodity-detail-transition-${status}`)).toBeFocused();
    }
    await page.keyboard.press('Enter');
    const dialog = page.getByTestId('status-transition-dialog');
    await expect(dialog.getByRole('heading', { name: 'Mark as Stolen' })).toBeVisible();
    await expect(dialog.getByTestId('status-transition-sale-price')).toHaveCount(0);
    await dialog.getByTestId('status-transition-date').fill('2026-12-01');
    await dialog.getByTestId('status-transition-confirm').click();
    await expect(dialog).toBeHidden();
    await expect(detail.getByTestId('commodity-detail-status-pill')).toHaveText('Stolen');
    await expect(detail.getByTestId('commodity-detail-terminal-status-date')).toContainText('2026');
    await expect(mark).toBeVisible();
  });

  test('offers a viewer the status without the menu', async ({ page, request }) => {
    const id = await create(request, { name: `Old radio ${run}`, status: 'lost' });
    await page.route('**/api/v1/groups/*/members', async (route) => {
      const response = await route.fetch();
      const json = await response.json();
      for (const member of json.data) member.attributes.role = 'viewer';
      await route.fulfill({ response, json });
    });
    await page.goto(itemHref(id));
    // The menu is also absent while the members load, so wait until the
    // header shows the role the page decides on.
    await expect(page.locator('header').getByTestId('current-role')).toHaveText('Viewer');
    const detail = page.getByTestId('page-commodity-detail');
    await expect(detail.getByTestId('commodity-detail-status-pill')).toHaveText('Lost');
    await expect(detail.getByTestId('commodity-detail-terminal-status-label')).toHaveText('Lost');
    await expect(detail.getByTestId('commodity-detail-change-status')).toHaveCount(0);
  });
});
