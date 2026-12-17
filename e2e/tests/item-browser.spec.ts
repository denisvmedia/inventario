import { expect, type Locator, type Page } from '@playwright/test';
import { fillCommodityWizardAndSubmit } from './includes/commodities.js';
import { test } from '../fixtures/app-fixture.js';
import {
  createCommodityViaAPI,
  deleteCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  resolveActiveGroup,
} from './includes/commodities-api.js';
import { createGroup, deleteGroup } from './includes/temporary-group.js';

const placeholders = { en: 'Search items…', cs: 'Hledat položky…', ru: 'Поиск предметов…' };

async function checkFit(page: Page, layout: Locator) {
  await expect(layout).toBeVisible();
  // The main pane can scroll sideways even when the document fits.
  const overflow = await layout.evaluate((element) => {
    const nodes = [
      document.documentElement,
      ...document.querySelectorAll(
        'main, [data-testid="commodities-toolbar"], [data-testid="commodities-pagination"]',
      ),
      element,
      ...element.querySelectorAll('[data-commodity-id]'),
    ];
    return nodes
      .filter((n) => n.scrollWidth > n.clientWidth + 1)
      .map((n) => ({
        node: n.getAttribute('data-testid') ?? n.tagName,
        width: n.clientWidth,
        scroll: n.scrollWidth,
      }));
  });
  expect(overflow).toEqual([]);
}

// Include labels and values that cannot fit even on wide screens, every
// custom column, a long price, and several simultaneous badges.
async function useLongValues(page: Page, areaId: string, slug: string, language: string) {
  const fields = Array.from({ length: 4 }, (_, i) => ({
    id: 'field' + i,
    name: 'F'.repeat(48) + i,
    type: 'text',
    options: [],
    templates: [],
  }));
  await page.addInitScript(
    ({ slug, fields, language }) => {
      localStorage.setItem('inventario-language', language);
      localStorage.setItem(
        'commodities:customFieldColumns:' + slug,
        JSON.stringify(fields.map((f) => f.id)),
      );
    },
    { slug, fields, language },
  );
  await page.route('**/api/v1/g/*/settings', async (route) => {
    const response = await route.fetch();
    await route.fulfill({
      response,
      json: { ...(await response.json()), appearanceLanguage: language },
    });
  });
  await page.route('**/api/v1/g/*/custom-fields', (route) =>
    route.fulfill({
      json: { data: fields.map((f) => ({ type: 'custom_fields', id: f.id, attributes: f })) },
    }),
  );
  await page.route('**/api/v1/g/*/commodities?**', (route) => {
    const attributes = {
      name: 'Cabinet' + 'x'.repeat(150),
      area_id: areaId,
      brand: 'B'.repeat(70),
      current_price: '123456789012345.67',
      status: 'written_off',
      draft: true,
      type: 'other',
      warranty_expires_at: '2099-12-31',
      custom_fields: Object.fromEntries(fields.map((f) => [f.id, 'V'.repeat(90) + f.id])),
    };
    return route.fulfill({
      json: {
        data: [{ id: 'long', type: 'commodities', attributes }],
        meta: { commodities: 250 },
      },
    });
  });
  for (const section of ['loans', 'services']) {
    await page.route('**/api/v1/g/*/' + section + '/counts?**', (route) =>
      route.fulfill({ json: { data: { long: 1 } } }),
    );
  }
}

test.describe('Item browser (#3250–3253, #3255)', () => {
  test.use({ hasTouch: true });

  for (const [language, hint] of Object.entries(placeholders)) {
    test(
      language + ' search hint, actions and columns fit in All Items and an area',
      async ({ page, request }) => {
        const auth = await extractApiAuth(page);
        const { slug } = await resolveActiveGroup(request, auth);
        const { areaId } = await ensureLocationAndArea(request, auth, slug);
        await useLongValues(page, areaId, slug, language);
        for (const path of ['commodities?area=' + areaId, 'areas/' + areaId + '?inactive=1']) {
          await page.setViewportSize({ width: 320, height: 640 });
          await page.goto('/g/' + slug + '/' + path + '&view=grid&page=5');
          const search = page.getByTestId('commodities-search');
          await expect(search).toHaveAttribute('placeholder', hint);
          await expect(search).toHaveAccessibleName(hint.slice(0, -1));
          // On a phone the filters wait in a panel; chips name the applied ones.
          const toggleFilters = page.getByTestId('commodities-toggle-filters');
          await expect(toggleFilters).toHaveAttribute('aria-expanded', 'false');
          await expect(page.getByTestId('commodities-filter-type')).toHaveCount(0);
          await expect(page.getByTestId('commodities-clear-filters')).toBeVisible();
          await toggleFilters.tap();
          await expect(page.getByTestId('commodities-filter-type')).toBeVisible();
          await page.keyboard.press('Escape');
          await expect(toggleFilters).toBeFocused();
          await page.evaluate(() => document.fonts.ready);
          for (const width of [320, 768, 1440]) {
            await page.setViewportSize({ width, height: 640 });
            await expect
              .poll(() =>
                search.evaluate((el: HTMLInputElement) => {
                  const input = getComputedStyle(el);
                  const sample = document.createElement('span');
                  sample.style.cssText = 'position:fixed;visibility:hidden;white-space:pre';
                  sample.style.fontFamily = input.fontFamily;
                  sample.style.fontSize = input.fontSize;
                  sample.style.fontWeight = input.fontWeight;
                  sample.textContent = el.placeholder;
                  document.body.appendChild(sample);
                  const text = sample.getBoundingClientRect().width;
                  sample.remove();
                  const available =
                    el.getBoundingClientRect().width -
                    parseFloat(input.paddingLeft) -
                    parseFloat(input.paddingRight) -
                    parseFloat(input.borderLeftWidth) -
                    parseFloat(input.borderRightWidth);
                  return available - text;
                }),
              )
              .toBeGreaterThanOrEqual(0);
            if (width === 320) {
              const help = page.getByTestId('commodities-search-help');
              await help.tap();
              await expect(page.locator('[data-slot="popover-content"]')).toBeVisible();
              await page.keyboard.press('Escape');
              await expect(help).toBeFocused();
            }
            for (const mode of ['grid', 'compact', 'list']) {
              // A phone keeps the layouts in the sort and layout menu.
              if (width < 640) await page.getByTestId('commodities-view-options').tap();
              await page.getByTestId('commodities-view-' + mode).click();
              await expect(page.getByRole('menu')).toHaveCount(0);
              const surface = page.getByTestId(
                mode === 'list' ? 'commodities-table' : 'commodities-grid',
              );
              await expect(surface.getByTestId('commodity-page-link')).toBeVisible();
              await checkFit(page, surface);
            }
            await expect(page.getByTestId('commodity-in-service-badge')).toBeVisible();
            await expect(page.getByTestId('commodity-lent-badge')).toBeVisible();
            const field = page.getByTestId('commodity-row-cf-field3');
            await expect(field).toBeVisible();
            await expect(field).toContainText('V'.repeat(90));
            expect(await field.evaluate((el) => el.scrollWidth <= el.clientWidth + 1)).toBe(true);
            if (width === 1440) {
              const sidebar = page.locator('[data-slot="sidebar-trigger"]').first();
              await sidebar.click();
              await expect(page.locator('[data-slot="sidebar"]').first()).toHaveAttribute(
                'data-state',
                'collapsed',
              );
              await checkFit(page, page.getByTestId('commodities-table'));
              await sidebar.click();
            }
          }
        }
      },
    );
  }

  test('Add item in an area files the item there, even after clearing filters', async ({
    page,
    request,
  }) => {
    const auth = await extractApiAuth(page);
    const { slug } = await resolveActiveGroup(request, auth);
    const { areaId } = await ensureLocationAndArea(request, auth, slug);
    const path = '/g/' + slug + '/areas/' + areaId;
    await page.goto(path + '?q=missing&area=other&unassigned=1');
    await page.getByTestId('commodities-clear-filters').click();
    await expect(page).toHaveURL((url) => url.pathname === path && !url.searchParams.has('q'));
    await page.getByTestId('commodities-add-button').click();
    const manual = page.getByTestId('commodity-form-ai-fill-manually');
    await expect(manual.or(page.locator('#commodity-name'))).toBeVisible();
    if (await manual.isVisible()) await manual.click();
    const name = 'Kitchen clock ' + Date.now();
    await fillCommodityWizardAndSubmit(page, { name, shortName: 'Clock', count: 1, type: 'other' });
    await expect(page).toHaveURL(/\/commodities\/[^/?]+/);
    const id = new URL(page.url()).pathname.split('/').pop()!;
    try {
      await page.goto(path + '?q=' + encodeURIComponent(name));
      await expect(page.locator(`[data-commodity-id="${id}"]`)).toContainText(name);
      await expect(page.getByTestId('area-detail-items-total')).toContainText('1');
    } finally {
      await deleteCommodityViaAPI(request, auth, slug, id);
    }
  });

  test('both destinations and selection work in every layout from both lists', async ({
    page,
    request,
  }) => {
    const auth = await extractApiAuth(page);
    const { slug, groupCurrency } = await resolveActiveGroup(request, auth);
    const { areaId } = await ensureLocationAndArea(request, auth, slug);
    const name = 'Lantern ' + Date.now();
    const { id } = await createCommodityViaAPI(
      request,
      auth,
      slug,
      { areaId, name },
      groupCurrency,
    );
    try {
      for (const inArea of [true, false]) {
        await page.setViewportSize({ width: inArea ? 390 : 1280, height: 800 });
        for (const mode of ['grid', 'compact', 'list']) {
          const path = inArea ? 'areas/' + areaId + '?' : 'commodities?area=' + areaId + '&';
          await page.goto(
            '/g/' + slug + '/' + path + 'q=' + encodeURIComponent(name) + '&view=' + mode +
              (mode === 'compact' ? '&page=2&per_page=24' : ''),
          );
          // A move or deletion may leave the bookmarked last page empty.
          // Keep the search, area and layout when replacing that entry.
          if (mode === 'compact') {
            await expect(page).not.toHaveURL(/[?&]page=2/)
            await expect(page).toHaveURL(/view=compact&per_page=24$/)
          }
          const origin = page.url();
          const item = page.locator(`[data-commodity-id="${id}"]`);
          const preview = item.locator('[data-commodity-preview]');
          const details = item.getByTestId('commodity-page-link');
          await expect(preview).toBeVisible();
          await expect(details).toBeVisible();
          const href = await preview.getAttribute('href');
          expect(await details.getAttribute('href')).toBe(href);
          expect(new URL(href!, origin).searchParams.get('from')).toBe(
            origin.slice(new URL(origin).origin.length),
          );
          const select = item.getByRole('checkbox');
          await select.tap();
          await expect(select).toBeChecked();
          await expect(page).toHaveURL(origin);
          await select.tap();
          if (mode === 'compact') {
            await item.getByTestId('commodity-card-inspect').tap();
            await expect(page.locator('[data-slot="popover-content"]')).toContainText(name);
            await page.keyboard.press('Escape');
            await expect(page).toHaveURL(origin);
          }
          if (inArea) await preview.tap();
          else await preview.press('Enter');
          await expect(page.getByTestId('sheet-commodity-detail')).toBeVisible();
          await page.goBack();
          await expect(page).toHaveURL(origin);
          if (inArea) await details.tap();
          else await details.press('Enter');
          await expect(page.getByTestId('page-commodity-detail')).toBeVisible();
          await page.goBack();
          await expect(page).toHaveURL(origin);
          await expect(item).toBeVisible();
        }
      }
    } finally {
      await deleteCommodityViaAPI(request, auth, slug, id);
    }
  });

  // #3329. A group of its own, so items other specs add to the shared group
  // do not move these off the first page.
  test('a selection stays across a visit to an item page and Back', async ({ page, request }) => {
    const auth = await extractApiAuth(page);
    const group = await createGroup(request, auth);
    try {
      const { areaId } = await ensureLocationAndArea(request, auth, group.slug);
      const ids: string[] = [];
      for (const name of ['Selection desk', 'Selection lamp', 'Selection shelf']) {
        ids.push((await createCommodityViaAPI(request, auth, group.slug, { areaId, name })).id);
      }
      await page.setViewportSize({ width: 1280, height: 800 });
      await page.goto('/g/' + group.slug + '/commodities?view=compact');
      const origin = page.url();
      const item = (id: string) => page.locator(`[data-commodity-id="${id}"]`);
      const select = (id: string) => item(id).getByRole('checkbox');
      const count = page.getByTestId('commodities-bulk-count');
      await select(ids[0]).click();
      await select(ids[1]).click();
      await expect(count).toHaveText('2 items selected');

      // Back from an item's page brings the selection back.
      await item(ids[0]).getByTestId('commodity-page-link').click();
      await expect(page.getByTestId('page-commodity-detail')).toBeVisible();
      await page.goBack();
      await expect(page).toHaveURL(origin);
      await expect(select(ids[0])).toBeChecked();
      await expect(select(ids[1])).toBeChecked();
      await expect(select(ids[2])).not.toBeChecked();
      await expect(count).toHaveText('2 items selected');

      // An item deleted on its page is no longer selected when Back returns
      // to the list. The delete opens the list anew, without a selection.
      await item(ids[1]).getByTestId('commodity-page-link').click();
      await expect(page.getByTestId('page-commodity-detail')).toBeVisible();
      await page.getByTestId('commodity-detail-delete').click();
      await page.getByTestId('confirm-accept').click();
      await expect(page.getByTestId('page-commodity-detail')).toBeHidden();
      await expect(item(ids[0])).toBeVisible();
      await expect(item(ids[1])).toHaveCount(0);
      await expect(count).toHaveCount(0);
      await page.goBack();
      await page.goBack();
      await expect(page).toHaveURL(origin);
      await expect(item(ids[1])).toHaveCount(0);
      await expect(select(ids[0])).toBeChecked();
      await expect(select(ids[2])).not.toBeChecked();
      await expect(count).toHaveText('1 item selected');

      // The sidebar's Items link starts without a selection, also from the
      // list itself, and Back brings the selection back.
      await page.locator('a[data-nav-id="items"]').click();
      await expect(page).not.toHaveURL(origin);
      await expect(item(ids[0])).toBeVisible();
      await expect(select(ids[0])).not.toBeChecked();
      await expect(count).toHaveCount(0);
      await page.goBack();
      await expect(page).toHaveURL(origin);
      await expect(select(ids[0])).toBeChecked();
      await expect(count).toHaveText('1 item selected');
      await page.locator('a[data-nav-id="locations"]').click();
      await expect(page).toHaveURL(/\/locations$/);
      await page.locator('a[data-nav-id="items"]').click();
      await expect(item(ids[0])).toBeVisible();
      await expect(select(ids[0])).not.toBeChecked();
      await expect(count).toHaveCount(0);
    } finally {
      await deleteGroup(request, auth, group);
    }
  });
});
