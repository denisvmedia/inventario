/**
 * Tab strips on a phone (#3289). Choosing the last tab of the item page,
 * the Inbox or Upcoming keeps the title, the first action and the panel in
 * place: the main region never gets wider than the screen. The item page
 * and Upcoming scroll the strip itself, reveal the selected tab and show
 * which way more tabs are; the Inbox wraps its filters onto a second row.
 * Each check runs with English, Czech and Russian labels, by touch, with
 * the arrow keys and from a direct link.
 */
import { expect, type Locator, type Page } from '@playwright/test';

import { test } from '../fixtures/app-fixture.js';
import {
  createCommodityViaAPI,
  deleteCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  resolveActiveGroup,
  type ApiAuth,
} from './includes/commodities-api.js';

const LANGUAGES = ['en', 'cs', 'ru'] as const;
const WIDTHS = [360, 390] as const;

// Labels that show the language is in place before a tab is chosen.
const LABELS = {
  en: { maintenance: 'Maintenance', inbox: 'Inbox', upcoming: 'Upcoming' },
  cs: { maintenance: 'Údržba', inbox: 'Schránka', upcoming: 'Nadcházející' },
  ru: { maintenance: 'Обслуживание', inbox: 'Входящие', upcoming: 'Предстоящие' },
} as const;

// Show the app in another language without changing the seeded group: it
// starts in that language, and the group settings keep it there instead of
// switching after they load.
async function useLanguage(page: Page, language: string) {
  await page.addInitScript((lang) => localStorage.setItem('inventario-language', lang), language);
  await page.route('**/api/v1/g/*/settings', async (route) => {
    const response = await route.fetch();
    const json = { ...(await response.json()), appearanceLanguage: language };
    await route.fulfill({ response, json });
  });
}

// The main regions and the document hold the page without scrolling
// sideways, and each element lies within the screen's width.
async function expectAligned(page: Page, elements: Locator[]) {
  await expect
    .poll(() =>
      page.evaluate(() =>
        [...document.querySelectorAll('main'), document.scrollingElement!]
          .filter((el) => el.scrollWidth > el.clientWidth || el.scrollLeft !== 0)
          .map((el) => `${el.tagName}.${el.className}: ${el.scrollWidth}/${el.clientWidth} at ${el.scrollLeft}`),
      ),
    )
    .toEqual([]);
  const width = page.viewportSize()!.width;
  for (const element of elements) {
    await expect(element).toBeVisible();
    const box = (await element.boundingBox())!;
    expect(box.x, await element.evaluate((el) => el.outerHTML.slice(0, 80))).toBeGreaterThanOrEqual(0);
    expect(box.x + box.width).toBeLessThanOrEqual(width + 0.5);
  }
}

// The tab lies in the visible part of its strip, clear of the scroll
// buttons over the strip's ends.
async function expectRevealed(tab: Locator) {
  await expect
    .poll(() =>
      tab.evaluate((el) => {
        const strip = el.closest('[data-slot="scrollable-tabs"]')!;
        const view = strip.querySelector('[data-slot="scrollable-tabs-viewport"]')!;
        let { left, right } = view.getBoundingClientRect();
        const back = strip.querySelector('[data-slot="scrollable-tabs-back"]');
        const forward = strip.querySelector('[data-slot="scrollable-tabs-forward"]');
        if (back) left = back.getBoundingClientRect().right;
        if (forward) right = forward.getBoundingClientRect().left;
        const r = el.getBoundingClientRect();
        return r.left >= left - 0.5 && r.right <= right + 0.5;
      }),
    )
    .toBe(true);
}

test.describe('Tab strips on a phone (#3289)', () => {
  test.use({ hasTouch: true });

  let auth: ApiAuth;
  let slug: string;
  const commodityIds: string[] = [];

  test.beforeEach(async ({ page, request }) => {
    auth = await extractApiAuth(page);
    slug = (await resolveActiveGroup(request, auth)).slug;
  });

  test.afterEach(async ({ request }) => {
    for (const id of commodityIds.splice(0)) {
      await deleteCommodityViaAPI(request, auth, slug, id).catch(() => {});
    }
  });

  for (const language of LANGUAGES) {
    for (const width of WIDTHS) {
      test(`item tabs stay in the strip at ${width} px in ${language}`, async ({ page, request }) => {
        const group = await resolveActiveGroup(request, auth);
        const { areaId } = await ensureLocationAndArea(request, auth, slug);
        const run = `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
        const { id } = await createCommodityViaAPI(
          request,
          auth,
          slug,
          { name: `Kitchen scale ${run}`, areaId },
          group.groupCurrency,
        );
        commodityIds.push(id);

        await useLanguage(page, language);
        await page.setViewportSize({ width, height: 844 });
        const href = `/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(id)}`;
        await page.goto(href);

        const strip = page.getByTestId('commodity-detail-tabs');
        const tab = (key: string) => page.getByTestId(`commodity-detail-tab-${key}`);
        const back = page.getByTestId('commodity-detail-tabs-scroll-back');
        const forward = page.getByTestId('commodity-detail-tabs-scroll-forward');
        const title = page.getByTestId('commodity-detail-name');
        const edit = page.getByTestId('commodity-detail-edit');
        const panel = page.getByRole('tabpanel');
        await expect(strip).toBeVisible();
        await expect(tab('maintenance')).toHaveText(LABELS[language].maintenance);

        // More tabs lie to the right of Details.
        await expect(tab('details')).toHaveAttribute('aria-selected', 'true');
        await expect(forward).toBeVisible();
        await expect(back).toHaveCount(0);

        // Touch: the strip scrolls to Maintenance, the page stays put.
        await tab('maintenance').tap();
        await expect(tab('maintenance')).toHaveAttribute('aria-selected', 'true');
        await expect(page).toHaveURL(/[?&]tab=maintenance/);
        await expectAligned(page, [title, edit, panel]);
        await expectRevealed(tab('maintenance'));
        await expect(back).toBeVisible();
        await expect(forward).toHaveCount(0);

        // The scroll button pages back towards Details.
        await back.tap();
        await expect(forward).toBeVisible();
        await expectAligned(page, [title, edit]);

        // Keyboard: Home, End and the arrows select a tab and reveal it.
        await tab('maintenance').focus();
        await page.keyboard.press('Home');
        await expect(tab('details')).toHaveAttribute('aria-selected', 'true');
        await expect(tab('details')).toBeFocused();
        await expect(page).not.toHaveURL(/[?&]tab=/);
        await expectRevealed(tab('details'));
        await page.keyboard.press('ArrowLeft');
        await expect(tab('maintenance')).toHaveAttribute('aria-selected', 'true');
        await expectRevealed(tab('maintenance'));
        await page.keyboard.press('ArrowLeft');
        await expect(tab('supplies')).toHaveAttribute('aria-selected', 'true');
        await expect(page).toHaveURL(/[?&]tab=supplies/);
        await expectRevealed(tab('supplies'));
        await page.keyboard.press('End');
        await expect(tab('maintenance')).toHaveAttribute('aria-selected', 'true');
        await expectAligned(page, [title, edit, panel]);
        // Tab moves on to the panel, which shows that it has the focus.
        await page.keyboard.press('Tab');
        await expect(panel).toBeFocused();
        expect(await panel.evaluate((el) => getComputedStyle(el).boxShadow)).not.toBe('none');

        // A direct link opens the strip on the selected tab.
        await page.goto(`${href}?tab=maintenance`);
        await expect(tab('maintenance')).toHaveAttribute('aria-selected', 'true');
        await expectRevealed(tab('maintenance'));
        await expect(back).toBeVisible();
        await expectAligned(page, [title, edit, panel]);
      });
    }
  }

  for (const language of LANGUAGES) {
    test(`Inbox filters wrap within the page in ${language}`, async ({ page }) => {
      await useLanguage(page, language);
      for (const width of [...WIDTHS, 455]) {
        await page.setViewportSize({ width, height: 844 });
        await page.goto(`/g/${encodeURIComponent(slug)}/inbox`);
        const title = page.getByTestId('page-inbox').getByRole('heading', { level: 1 });
        await expect(title).toHaveText(LABELS[language].inbox);
        const last = page.getByTestId('inbox-tab-intake');
        await last.tap();
        await expect(last).toHaveAttribute('aria-selected', 'true');
        await expect(page).toHaveURL(/[?&]reason=intake/);
        await expectAligned(page, [title, page.getByTestId('inbox-tab-all'), last, page.getByRole('tabpanel')]);
      }
    });

    test(`Upcoming tabs stay in the strip in ${language}`, async ({ page }) => {
      await useLanguage(page, language);
      for (const width of WIDTHS) {
        await page.setViewportSize({ width, height: 844 });
        await page.goto(`/g/${encodeURIComponent(slug)}/upcoming`);
        const title = page.getByTestId('page-upcoming').getByRole('heading', { level: 1 });
        await expect(title).toHaveText(LABELS[language].upcoming);
        const tabs = page.getByTestId('upcoming-tabs').getByRole('tab');
        const last = tabs.last();
        await last.tap();
        await expect(last).toHaveAttribute('aria-selected', 'true');
        await expect(page).toHaveURL(/[?&]kind=/);
        await expectRevealed(last);
        await expectAligned(page, [title, page.getByTestId('upcoming-window'), page.getByRole('tabpanel')]);

        await last.focus();
        await page.keyboard.press('Home');
        await expect(tabs.first()).toHaveAttribute('aria-selected', 'true');
        await expect(page).not.toHaveURL(/[?&]kind=/);
        await expectRevealed(tabs.first());
      }
    });
  }
});
