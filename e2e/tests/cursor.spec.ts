/**
 * The mouse cursor follows what a control does. A control that opens
 * another page (a link) shows the hand; a control that acts in place (a
 * button) shows the arrow, and so does a disabled one; a text field shows
 * the I-beam. Tailwind v4 leaves buttons on the browser's arrow, so a
 * control that navigates shows the hand by being a real link.
 *
 * The check reads the computed cursor of the element the pointer would be
 * over, in the middle of each control: for a whole-card link that is
 * whatever sits on top of the card.
 */
import { expect, type Locator } from "@playwright/test";

import { test } from "../fixtures/app-fixture.js";
import {
  createCommodityViaAPI,
  deleteCommodityTagsViaAPI,
  deleteCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  resolveActiveGroup,
  type ApiAuth,
} from "./includes/commodities-api.js";

const HAND = "pointer";
const ARROW = "default";

// The cursor shown over the middle of the element.
async function cursorOver(target: Locator): Promise<string> {
  await target.scrollIntoViewIfNeeded();
  const box = await target.boundingBox();
  if (!box) throw new Error("cursorOver: the element has no box");
  return target.page().evaluate(
    ([x, y]) => {
      const el = document.elementFromPoint(x, y);
      return el ? getComputedStyle(el).cursor : "";
    },
    [box.x + box.width / 2, box.y + box.height / 2],
  );
}

// The cursor the element sets for itself; a disabled button lets the
// pointer through to what is under it, so it is read directly.
function ownCursor(target: Locator): Promise<string> {
  return target.evaluate((el) => getComputedStyle(el).cursor);
}

test.describe("Cursor: links show the hand, buttons the arrow", () => {
  let auth: ApiAuth;
  let slug: string;
  let run: string;
  const ids: string[] = [];

  test.beforeEach(async ({ page, request }) => {
    auth = await extractApiAuth(page);
    const group = await resolveActiveGroup(request, auth);
    slug = group.slug;
    const { areaId } = await ensureLocationAndArea(request, auth, slug);
    run = `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
    // One more item than the smallest page, so the list has a second page,
    // each with a tag chip; and one item marked as draft, which the list
    // hides and the inbox notice counts.
    const create = (name: string, draft = false) =>
      createCommodityViaAPI(
        request,
        auth,
        slug,
        { name, areaId, shortName: "Item", tags: [`cursor-${run}`], draft },
        group.groupCurrency,
      ).then(({ id }) => ids.push(id));
    await Promise.all([
      ...Array.from({ length: 25 }, (_, i) =>
        create(`Cursor item ${String(i).padStart(2, "0")} ${run}`),
      ),
      create(`Cursor draft ${run}`, true),
    ]);
  });

  test.afterEach(async ({ request }) => {
    for (const id of ids.splice(0)) {
      await deleteCommodityViaAPI(request, auth, slug, id).catch(() => {});
    }
    await deleteCommodityTagsViaAPI(request, auth, slug, `cursor-${run}`).catch(() => {});
  });

  test("on the items list, its menus and the sidebar", async ({ page }) => {
    await page.goto(
      `/g/${encodeURIComponent(slug)}/commodities?q=${run}&view=grid&per_page=24`,
    );
    const cards = page.getByTestId("commodity-card");
    await expect(cards).toHaveCount(24);
    const card = cards.first();

    // Links: the card opens Quick view, Details the item page, the tag chip
    // the list of the tag's items, the page number the next page.
    expect(await cursorOver(card)).toBe(HAND);
    expect(await cursorOver(card.getByTestId("commodity-page-link"))).toBe(HAND);
    expect(await cursorOver(card.getByTestId("commodity-card-tag").first())).toBe(HAND);
    const pager = page.getByTestId("commodities-pagination");
    expect(await cursorOver(pager.getByTestId("commodities-pagination-page-2"))).toBe(HAND);
    const sidebarEntry = page.locator('[data-slot="sidebar"] a[data-nav-id]').first();
    expect(await cursorOver(sidebarEntry)).toBe(HAND);

    // The inbox notice: Show hidden items acts on the list, Open inbox
    // opens a page.
    const notice = page.getByTestId("items-inbox-notice");
    await expect(notice).toBeVisible();
    expect(await cursorOver(notice.getByRole("button", { name: "Show hidden items" }))).toBe(
      ARROW,
    );
    expect(await cursorOver(notice.getByTestId("items-inbox-notice-open"))).toBe(HAND);

    // Buttons: a layout switch acts in place, Add item opens a dialog, and
    // Previous on the first page is disabled.
    expect(await cursorOver(page.getByTestId("commodities-view-compact"))).toBe(ARROW);
    expect(await cursorOver(page.getByTestId("commodities-add-button"))).toBe(ARROW);
    const previous = pager.locator("button[disabled]");
    await expect(previous).toHaveCount(1);
    expect(await ownCursor(previous)).toBe(ARROW);

    // A text field keeps the I-beam.
    expect(await ownCursor(page.getByTestId("commodities-search"))).toBe("text");

    // In a menu, an entry that opens a page is a link; one that acts is not.
    await page.getByTestId("user-menu").click();
    const profile = page.locator(".dropdown-item--profile");
    await expect(profile).toBeVisible();
    expect(await cursorOver(profile)).toBe(HAND);
    expect(await cursorOver(page.getByTestId("sign-out"))).toBe(ARROW);
  });
});
