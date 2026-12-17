import { expect, type APIRequestContext, type Page } from '@playwright/test';
import { test } from '../fixtures/app-fixture.js';
import {
  createCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  type ApiAuth,
  type CreateCommodityParams,
} from './includes/commodities-api.js';
import { createGroup, deleteGroup } from './includes/temporary-group.js';

const PHONE = { width: 360, height: 740 };

// The Filters button's label, to know the page is in the language asked for.
const FILTERS: Record<string, string> = { en: 'Filters', cs: 'Filtry', ru: 'Фильтры' };

type Item = Omit<CreateCommodityParams, 'areaId'> & { lent?: boolean };

// Items named "<prefix> 01", "<prefix> 02", ... in one area.
function namedItems(prefix: string, count: number): Item[] {
  return Array.from({ length: count }, (_, i) => ({
    name: `${prefix} ${String(i + 1).padStart(2, '0')}`,
  }));
}

// Each test runs in a group of its own with the items it needs, so what
// other specs leave in the shared group (an intake batch, more items to
// review) neither moves the list nor changes what it holds.
async function inOwnGroup(
  request: APIRequestContext,
  auth: ApiAuth,
  seed: Item[],
  run: (slug: string, ids: string[]) => Promise<void>,
) {
  const group = await createGroup(request, auth);
  try {
    const { areaId } = await ensureLocationAndArea(request, auth, group.slug);
    const ids: string[] = [];
    for (const { lent, ...item } of seed) {
      const { id } = await createCommodityViaAPI(request, auth, group.slug, { areaId, ...item });
      ids.push(id);
      if (lent) {
        const loan = await request.post(
          `/api/v1/g/${encodeURIComponent(group.slug)}/commodities/${encodeURIComponent(id)}/loans`,
          {
            headers: {
              'Content-Type': 'application/vnd.api+json',
              Accept: 'application/vnd.api+json',
              Authorization: `Bearer ${auth.accessToken}`,
              'X-CSRF-Token': auth.csrfToken,
            },
            data: {
              data: {
                type: 'commodity_loans',
                attributes: {
                  borrower_name: 'Phone toolbar borrower',
                  lent_at: new Date().toISOString().slice(0, 10),
                },
              },
            },
          },
        );
        expect(loan.ok(), await loan.text()).toBeTruthy();
      }
    }
    await run(group.slug, ids);
  } finally {
    await deleteGroup(request, auth, group);
  }
}

async function useLanguage(page: Page, language: string) {
  await page.evaluate((l) => localStorage.setItem('inventario-language', l), language);
  await page.route('**/api/v1/g/*/settings', async (route) => {
    const response = await route.fetch();
    await route.fulfill({
      response,
      json: { ...(await response.json()), appearanceLanguage: language },
    });
  });
}

// Every control of the toolbar keeps its full label, its height and its
// place inside the window.
async function expectToolbarFits(page: Page) {
  const problems = await page.getByTestId('commodities-toolbar').evaluate((toolbar) =>
    Array.from(toolbar.querySelectorAll<HTMLElement>('button, input'))
      .filter((el) => el.getClientRects().length > 0)
      .map((el) => {
        const r = el.getBoundingClientRect();
        return {
          id: el.dataset.testid ?? el.textContent ?? el.tagName,
          clipped: el.scrollWidth > el.clientWidth + 1,
          outside: r.left < 0 || r.right > window.innerWidth + 0.5,
          short: r.height < 32,
        };
      })
      .filter((p) => p.clipped || p.outside || p.short),
  );
  expect(problems).toEqual([]);
}

test.describe('Phone item toolbar (#3298)', () => {
  test.use({ hasTouch: true });

  test('the first item, its name and a detail fit at 360 × 740 in every layout and language', async ({
    page,
    request,
  }) => {
    const auth = await extractApiAuth(page);
    // A draft brings up the review notice above the list.
    const seed = [...namedItems('Phone toolbar item', 5), { name: 'Phone toolbar draft', draft: true }];
    await inOwnGroup(request, auth, seed, async (slug) => {
      await page.setViewportSize(PHONE);
      for (const language of ['en', 'cs', 'ru']) {
        await useLanguage(page, language);
        for (const view of ['grid', 'compact', 'list']) {
          await page.goto('/g/' + slug + '/commodities?view=' + view);
          await expect(page.getByTestId('items-inbox-notice')).toBeVisible();
          await expect(page.locator('[data-commodity-id]').first()).toBeVisible();
          await page.evaluate(() => document.fonts.ready);
          await expect(page.getByTestId('commodities-toggle-filters')).toHaveText(
            FILTERS[language],
          );
          await expect(page.getByTestId('commodities-toggle-filters')).toHaveAttribute(
            'aria-expanded',
            'false',
          );
          await expect(page.getByTestId('commodities-active-filters')).toHaveCount(0);
          await expectToolbarFits(page);
          // Read the first item at once: other specs may add items meanwhile.
          const first = await page.evaluate(() => {
            const item = document.querySelector('[data-commodity-id]')!;
            const title = item.querySelector<HTMLElement>(
              '[data-testid="commodity-card-title"], [data-testid="commodity-row-title"]',
            )!;
            const detail = title.nextElementSibling as HTMLElement;
            const box = (el: HTMLElement) => {
              const r = el.getBoundingClientRect();
              return { top: r.top, bottom: r.bottom, right: r.right, text: el.innerText };
            };
            return {
              title: box(title),
              detail: box(detail),
              fontSize: parseFloat(getComputedStyle(title).fontSize),
              height: window.innerHeight,
              width: window.innerWidth,
            };
          });
          const where = `${language} ${view}`;
          expect(first.title.text, where).not.toBe('');
          expect(first.detail.text, where).not.toBe('');
          expect(first.title.top, where).toBeGreaterThanOrEqual(0);
          expect(first.detail.bottom, where).toBeLessThanOrEqual(first.height);
          expect(first.detail.right, where).toBeLessThanOrEqual(first.width);
          expect(first.fontSize, where).toBeGreaterThanOrEqual(14);
        }
      }
    });
  });

  test('the filter panel keeps every filter, names the applied ones and returns the focus', async ({
    page,
    request,
  }) => {
    const auth = await extractApiAuth(page);
    // One item in use is lent out; the search below matches them all.
    const seed: Item[] = [
      { name: 'Alpha lamp', lent: true },
      { name: 'Beta chair' },
      { name: 'Gamma desk', status: 'sold' },
      { name: 'Delta shelf' },
    ];
    await inOwnGroup(request, auth, seed, async (slug) => {
      await page.setViewportSize(PHONE);
      const list = '/g/' + slug + '/commodities';
      const trigger = page.getByTestId('commodities-toggle-filters');
      const panel = page.getByTestId('commodities-filters-panel');

      // The translated labels fit the panel, and every filter is there.
      for (const language of ['cs', 'ru', 'en']) {
        await useLanguage(page, language);
        await page.goto(list + '?view=compact');
        await expect(trigger).toHaveText(FILTERS[language]);
        await trigger.focus();
        await page.keyboard.press('Enter');
        await expect(panel).toBeVisible();
        await expect(page.getByTestId('commodities-filter-type')).toBeFocused();
        for (const id of [
          'type',
          'status',
          'location',
          'area',
          'warranty',
          'tags',
          'lent-out',
          'unassigned',
          'missing',
        ]) {
          await expect(panel.getByTestId('commodities-filter-' + id)).toBeVisible();
        }
        await expect(panel.getByTestId('commodities-toggle-inactive')).toBeVisible();
        await expect(panel.getByTestId('commodities-sort')).toHaveCount(0);
        const overflow = await panel.evaluate((el) => {
          const outer = el.getBoundingClientRect();
          return Array.from(el.querySelectorAll<HTMLElement>('button'))
            .filter((b) => b.getClientRects().length > 0)
            .filter((b) => {
              const r = b.getBoundingClientRect();
              return (
                b.scrollWidth > b.clientWidth + 1 || r.left < outer.left || r.right > outer.right
              );
            })
            .map((b) => b.dataset.testid ?? b.textContent);
        });
        expect(overflow, language).toEqual([]);
        await page.keyboard.press('Escape');
        await expect(panel).toBeHidden();
        await expect(trigger).toBeFocused();
      }

      // Pick two filters; they apply at once and the URL records them.
      await page.goto(list + '?view=compact&q=a');
      const listUrl = page.url();
      await trigger.tap();
      await page.getByTestId('commodities-filter-status').click();
      await page.getByRole('menuitemcheckbox', { name: 'In Use' }).click();
      // The menu closes onto its button, inside the panel.
      await expect(page.getByRole('menu')).toHaveCount(0);
      await expect(page.getByTestId('commodities-filter-status')).toBeFocused();
      await expect(panel).toBeVisible();
      await page.getByTestId('commodities-filter-lent-out').click();
      await expect(page).toHaveURL(/status=in_use/);
      await expect(page).toHaveURL(/lent_out=1/);
      // The panel's last button says how many items the list now holds.
      const done = page.getByTestId('commodities-filters-done');
      await expect
        .poll(async () => {
          const shown = /^Show (\d+) items?$/.exec(await done.innerText())?.[1];
          const listed = await page.locator('[data-commodity-id]').count();
          return shown === undefined ? 'loading' : `${shown} shown, ${listed} listed`;
        })
        .toMatch(/^([1-9]\d*) shown, \1 listed$/);
      await done.click();
      await expect(panel).toBeHidden();
      await expect(trigger).toBeFocused();
      // Closing the panel keeps the URL the filters wrote.
      await expect(page).toHaveURL(/status=in_use/);
      expect(new URL(page.url()).searchParams.get('q')).toBe('a');

      // The bar says how many filters apply and which.
      const chips = page.getByTestId('commodities-active-filter');
      await expect(chips).toHaveText(['In Use', 'Lent out']);
      await expect(trigger).toContainText('2');
      await expect(trigger).toHaveAccessibleName('Filters 2 filters applied');
      await expect(chips.first()).toHaveAccessibleName('Remove filter: In Use');

      // Removing one keeps the other and the search, and moves the focus on.
      await chips.first().press('Enter');
      await expect(chips).toHaveText(['Lent out']);
      await expect(chips.first()).toBeFocused();
      await expect(page).not.toHaveURL(/status=/);
      await expect(page).toHaveURL(/lent_out=1/);
      expect(new URL(page.url()).searchParams.get('q')).toBe('a');

      // A filter changed in the panel later still shows after it closes.
      await trigger.tap();
      await page.getByTestId('commodities-filter-missing').click();
      await page.getByTestId('commodities-filter-missing-noPhoto').click();
      await expect(page.getByRole('menu')).toHaveCount(0);
      await panel.getByRole('button', { name: 'Close' }).click();
      await expect(panel).toBeHidden();
      await expect(chips).toHaveText(['Lent out', 'No photo']);
      await expect(page).toHaveURL(/no_photo=1/);

      // Clearing all of them leaves the focus on the Filters button.
      await page.getByTestId('commodities-clear-filters').tap();
      await expect(page.getByTestId('commodities-active-filters')).toHaveCount(0);
      await expect(trigger).toBeFocused();
      await expect(page).not.toHaveURL(/lent_out/);
      expect(page.url().split('?')[0]).toBe(listUrl.split('?')[0]);

      // Clear filters in the panel goes with the last filter; the focus moves
      // to the button that closes the panel.
      await page.goto(list + '?view=compact&lent_out=1');
      await trigger.tap();
      const panelClear = panel.getByTestId('commodities-filters-panel-clear');
      await panelClear.focus();
      await page.keyboard.press('Enter');
      await expect(panelClear).toHaveCount(0);
      await expect(page).not.toHaveURL(/lent_out/);
      await expect(done).toBeFocused();
      await page.keyboard.press('Enter');
      await expect(panel).toBeHidden();
      await expect(trigger).toBeFocused();
    });
  });

  test('Back closes the filter panel and keeps the filters picked in it (#3326)', async ({
    page,
    request,
  }) => {
    const auth = await extractApiAuth(page);
    const seed: Item[] = [{ name: 'Alpha lamp', lent: true }, { name: 'Beta chair' }];
    await inOwnGroup(request, auth, seed, async (slug) => {
      await page.setViewportSize(PHONE);
      const list = '/g/' + slug + '/commodities';
      // The page the list is opened from; the group's start page is the list.
      const before = '/g/' + slug + '/locations';
      const trigger = page.getByTestId('commodities-toggle-filters');
      const panel = page.getByTestId('commodities-filters-panel');
      const items = page.locator('[data-commodity-id]');
      const onList = (url: URL) => url.pathname === list && url.searchParams.get('lent_out') === '1';
      // The history entries the open panel added (dialog-phone.ts).
      const panelEntries = () =>
        page.evaluate(() => (history.state?.inventarioDialogs ?? []).length as number);
      // The list opened from another page, so a step back that leaves it shows.
      async function openListAndFilter() {
        await page.goto(before);
        await page.goto(list + '?view=compact');
        await expect(items).toHaveCount(2);
        await trigger.tap();
        await expect(panel).toBeVisible();
        await page.getByTestId('commodities-filter-lent-out').click();
        await expect(page).toHaveURL(onList);
        await expect(items).toHaveCount(1);
        expect(await panelEntries()).toBe(1);
      }

      // Back closes the panel, stays on the list and keeps the filter.
      await openListAndFilter();
      await page.goBack();
      await expect(panel).toBeHidden();
      await expect(trigger).toBeFocused();
      await expect(page).toHaveURL(onList);
      await expect(items).toHaveCount(1);
      await expect(page.getByTestId('commodities-active-filter')).toHaveText(['Lent out']);
      // Forward does not open the panel again, and the panel's entry is no
      // stop of its own: the next step back leaves the list, without
      // bringing back a filter removed since.
      await page.goForward();
      await page.evaluate(
        () => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))),
      );
      await expect(panel).toBeHidden();
      await expect(page).toHaveURL(onList);
      await expect(items).toHaveCount(1);
      expect(await panelEntries()).toBe(0);
      await page.getByTestId('commodities-active-filter').click();
      await expect(items).toHaveCount(2);
      await page.goBack();
      await expect(page).toHaveURL((url) => url.pathname === before);

      // Done, Escape and a tap outside keep the filter too, and the panel
      // takes its entry off, so one step back leaves the list, after Forward
      // too.
      for (const close of ['done', 'escape', 'outside']) {
        await openListAndFilter();
        if (close === 'done') await page.getByTestId('commodities-filters-done').click();
        else if (close === 'escape') await page.keyboard.press('Escape');
        else await page.touchscreen.tap(PHONE.width / 2, 20);
        await expect(panel, close).toBeHidden();
        await expect(trigger, close).toBeFocused();
        await expect(page, close).toHaveURL(onList);
        await expect.poll(panelEntries, { message: close }).toBe(0);
        await expect(items, close).toHaveCount(1);
        await page.goForward();
        await page.evaluate(
          () => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))),
        );
        await expect(panel, close).toBeHidden();
        expect(await panelEntries(), close).toBe(0);
        await page.goBack();
        await expect(page, close).toHaveURL((url) => url.pathname === before);
      }
    });
  });

  test('turning the phone keeps the search focus and an open save view dialog', async ({
    page,
    request,
  }) => {
    const auth = await extractApiAuth(page);
    await inOwnGroup(request, auth, namedItems('Phone toolbar item', 3), async (slug) => {
      const upright = { width: 390, height: 844 };
      const sideways = { width: 844, height: 390 };
      await page.setViewportSize(upright);
      await page.goto('/g/' + slug + '/commodities?view=compact&status=in_use');
      const search = page.getByTestId('commodities-search');
      await search.click();
      await search.pressSequentially('item');

      // The wide toolbar takes over without taking the search box away.
      await page.setViewportSize(sideways);
      await expect(page.getByTestId('commodities-filter-type')).toBeVisible();
      await expect(search).toBeFocused();
      await expect(search).toHaveValue('item');
      await page.setViewportSize(upright);
      await expect(page.getByTestId('commodities-toggle-filters')).toBeVisible();
      await expect(search).toBeFocused();
      await expect(search).toHaveValue('item');

      // An open save view dialog keeps the name typed into it.
      await page.getByTestId('saved-views-menu').click();
      await page.getByTestId('saved-views-save-new').click();
      const name = page.getByTestId('saved-view-name');
      await name.fill('Turned phone view');
      await page.setViewportSize(sideways);
      await expect(page.getByTestId('commodities-filter-type')).toBeVisible();
      await expect(page.getByTestId('saved-view-dialog')).toBeVisible();
      await expect(name).toHaveValue('Turned phone view');
      await expect(name).toBeFocused();
      await page.setViewportSize(upright);
      await expect(page.getByTestId('commodities-toggle-filters')).toBeAttached();
      await expect(page.getByTestId('saved-view-dialog')).toBeVisible();
      await expect(name).toHaveValue('Turned phone view');
      await page.getByTestId('saved-view-cancel').click();
      await expect(page.getByTestId('saved-view-dialog')).toBeHidden();
    });
  });

  test('sort and layout share one menu on a phone', async ({ page, request }) => {
    const auth = await extractApiAuth(page);
    await inOwnGroup(request, auth, namedItems('Phone toolbar item', 3), async (slug) => {
      await page.setViewportSize(PHONE);
      await page.goto('/g/' + slug + '/commodities?view=grid');
      const menu = page.getByTestId('commodities-view-options');
      await expect(menu).toHaveAccessibleName('Sort and layout');

      await menu.tap();
      await expect(page.getByTestId('commodities-sort-option-name')).toHaveAttribute(
        'aria-checked',
        'true',
      );
      await page.getByTestId('commodities-sort-option-purchase_date').click();
      await expect(page).toHaveURL(/sort=-purchase_date/);
      await expect(menu).toBeFocused();

      await expect(page.getByRole('menu')).toHaveCount(0);
      await menu.tap();
      await expect(page.getByTestId('commodities-sort-desc')).toHaveAttribute('aria-checked', 'true');
      await page.getByTestId('commodities-sort-asc').click();
      await expect(page).toHaveURL(/sort=purchase_date/);

      await expect(page.getByRole('menu')).toHaveCount(0);
      await menu.tap();
      await expect(page.getByTestId('commodities-view-grid')).toHaveAttribute('aria-checked', 'true');
      await page.getByTestId('commodities-view-compact').click();
      await expect(page).toHaveURL(/view=compact/);
      await expect(page.getByTestId('commodities-grid')).toHaveAttribute('data-view', 'compact');
      await expect(page).toHaveURL(/sort=purchase_date/);
    });
  });

  test('viewing an item keeps the URL, the scroll position and the selection', async ({
    page,
    request,
  }) => {
    const auth = await extractApiAuth(page);
    await inOwnGroup(request, auth, namedItems('Phone toolbar item', 14), async (slug) => {
      await page.setViewportSize(PHONE);
      await page.goto('/g/' + slug + '/commodities?view=compact&inactive=1&per_page=24');
      const items = page.locator('[data-commodity-id]');
      await expect(items.nth(8)).toBeVisible();
      await expect(page.getByTestId('commodities-active-filter')).toHaveCount(1);
      const origin = page.url();

      await items.nth(1).getByTestId('commodity-select').tap();
      await expect(items.nth(1).getByTestId('commodity-select')).toBeChecked();
      const target = items.nth(6);
      const id = await target.getAttribute('data-commodity-id');
      await target.scrollIntoViewIfNeeded();
      const scrolled = await page.evaluate(() => window.scrollY);
      expect(scrolled).toBeGreaterThan(0);

      // Quick view opens over the list and closes back onto it.
      await target.locator('[data-commodity-preview]').tap();
      await expect(page.getByTestId('sheet-commodity-detail')).toBeVisible();
      await page.keyboard.press('Escape');
      await expect(page.getByTestId('sheet-commodity-detail')).toBeHidden();
      await expect(page).toHaveURL(origin);
      await expect(items.nth(1).getByTestId('commodity-select')).toBeChecked();
      expect(Math.abs((await page.evaluate(() => window.scrollY)) - scrolled)).toBeLessThan(2);
      await expect(page.getByTestId('commodities-active-filter')).toHaveCount(1);

      // The full page returns to the same place in the list.
      await target.getByTestId('commodity-page-link').tap();
      await expect(page.getByTestId('page-commodity-detail')).toBeVisible();
      await page.goBack();
      await expect(page).toHaveURL(origin);
      await expect(page.locator(`[data-commodity-id="${id}"]`)).toBeInViewport();
      await expect
        .poll(async () => Math.abs((await page.evaluate(() => window.scrollY)) - scrolled))
        .toBeLessThan(2);
      await expect(page.getByTestId('commodities-active-filter')).toHaveCount(1);
    });
  });
});
