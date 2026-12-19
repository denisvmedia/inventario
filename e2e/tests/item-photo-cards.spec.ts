/**
 * E2E coverage for item photos on the items list and the item page (#2797).
 *
 *   1. The items list switches between photo cards, compact cards and the
 *      list, remembers the choice, and offers 24, 48 or 96 items per page,
 *      remembered on the device.
 *   2. An item with photos shows its cover on a photo card and on the item
 *      page; the cover on the item page opens the viewer, which walks
 *      through the item's photos.
 */
import * as fs from "node:fs";
import * as path from "node:path";

import { expect, type APIRequestContext, type Locator, type Page } from "@playwright/test";

import { test } from "../fixtures/app-fixture.js";
import {
  createCommodityViaAPI,
  deleteCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  resolveActiveGroup,
  type ApiAuth,
} from "./includes/commodities-api.js";

test.describe("Item photos on cards and on the item page (#2797)", () => {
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

  async function create(request: APIRequestContext, name: string): Promise<string> {
    const { id } = await createCommodityViaAPI(
      request,
      auth,
      slug,
      { name, areaId, shortName: "Item" },
      groupCurrency,
    );
    commodityIds.push(id);
    return id;
  }

  const list = (query: string) => `/g/${encodeURIComponent(slug)}/commodities?${query}`;

  test("the list switches layouts and page sizes and remembers both", async ({
    page,
    request,
  }) => {
    // One more item than the smallest page, so the page size choice shows.
    for (let i = 0; i < 25; i += 1) {
      await create(request, `Shelf item ${String(i).padStart(2, "0")} ${run}`);
    }

    // `view=grid` pins the photo cards whatever this user's default view is.
    await page.goto(list(`q=${run}&view=grid`));
    const cards = page.getByTestId("commodity-card");
    await expect(cards).toHaveCount(24);
    await expect(page.getByTestId("commodities-grid")).toHaveAttribute("data-view", "grid");
    await expect(cards.first()).toHaveAttribute("data-variant", "photo");
    // An item without a photo shows its type icon in the photo box.
    await expect(cards.first().getByTestId("commodity-card-thumb")).toHaveAttribute(
      "data-state",
      "fallback",
    );
    // Two cards a row on a phone, four or more on a wide window.
    await page.setViewportSize({ width: 390, height: 844 });
    await expect.poll(() => cardsInFirstRow(page)).toBe(2);
    await page.setViewportSize({ width: 1600, height: 1000 });
    await expect.poll(() => cardsInFirstRow(page)).toBeGreaterThanOrEqual(4);

    await page.getByTestId("commodities-view-compact").click();
    await expect(page.getByTestId("commodities-grid")).toHaveAttribute("data-view", "compact");
    await expect(cards.first()).toHaveAttribute("data-variant", "compact");

    // Without `view` in the URL, the last layout picked on this device applies.
    await page.goto(list(`q=${run}`));
    await expect(page.getByTestId("commodities-grid")).toHaveAttribute("data-view", "compact");

    await page.getByTestId("commodities-view-list").click();
    await expect(page.getByTestId("commodities-table")).toBeVisible();
    await page.getByTestId("commodities-view-grid").click();
    await expect(page.getByTestId("commodities-grid")).toHaveAttribute("data-view", "grid");

    await expect(page.getByTestId("commodities-pagination")).toBeVisible();
    await page.getByTestId("commodities-page-size").click();
    await page.getByRole("option", { name: "48", exact: true }).click();
    await expect(page).toHaveURL(/[?&]per_page=48\b/);
    await expect(cards).toHaveCount(25);
    await expect(page.getByTestId("commodities-pagination")).toHaveCount(0);

    // Without `per_page` in the URL, the last page size picked applies.
    await page.goto(list(`q=${run}`));
    await expect(cards).toHaveCount(25);
    await expect(page.getByTestId("commodities-page-size")).toHaveText(/48/);
  });

  test("the cover shows on the card and the item page, and opens the item's photos", async ({
    page,
    request,
    browserName,
  }) => {
    const name = `Camera ${run}`;
    const id = await create(request, name);
    const itemPage = `/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(id)}`;

    await page.goto(itemPage);
    await expect(page.getByTestId("page-commodity-detail")).toBeVisible();
    // No photo yet: the small type tile, no cover.
    await expect(page.getByTestId("commodity-detail-thumb")).toHaveAttribute(
      "data-state",
      "fallback",
    );
    await expect(page.getByTestId("commodity-detail-cover")).toHaveCount(0);

    await page.getByTestId("commodity-detail-tab-files").click();
    await uploadPhotos(page, run, 2);

    await page.reload();
    const cover = page.getByTestId("commodity-detail-cover");
    await expect(cover).toBeVisible();
    await expect(cover.getByTestId("commodity-detail-thumb")).toHaveAttribute(
      "data-state",
      "image",
    );
    await expect(cover.getByTestId("commodity-detail-photo-count")).toHaveText(/2/);
    // Beside the name on a wide window, above it on a phone.
    const heading = page.getByRole("heading", { level: 1, name });
    await page.setViewportSize({ width: 1280, height: 900 });
    await expect
      .poll(async () => (await box(cover)).right <= (await box(heading)).left)
      .toBe(true);
    await page.setViewportSize({ width: 390, height: 844 });
    await expect
      .poll(async () => (await box(cover)).bottom <= (await box(heading)).top)
      .toBe(true);
    await page.setViewportSize({ width: 1280, height: 900 });

    // The cover is a button: Enter opens the viewer, and Next walks to the
    // other photo.
    await cover.focus();
    await page.keyboard.press("Enter");
    const viewer = page.getByTestId("file-image-viewer");
    await expect(viewer).toBeVisible();
    const position = viewer.getByTestId("image-viewer-position");
    await expect(position).toHaveText(/[12] \/ 2/);
    const photo = viewer.getByTestId("image-viewer-img");
    await expect(photo).toHaveAttribute("src", /disposition=inline/);
    const open = viewer.getByTestId("image-viewer-open");
    await expect(open).toHaveAttribute("href", (await photo.getAttribute("src"))!);
    const [tab] = await Promise.all([page.waitForEvent("popup"), open.click()]);
    await expect(tab.locator("img")).toBeVisible();
    await tab.close();
    const [download] = await Promise.all([
      page.waitForEvent("download"),
      viewer.getByTestId("image-viewer-download").click(),
    ]);
    expect(download.suggestedFilename()).toMatch(/^photo-[12]-.+\.jpg$/);
    const before = await position.textContent();
    await viewer.getByTestId("image-viewer-reset").click();
    await viewer.getByTestId("image-viewer-next").click();
    await expect(position).not.toHaveText(before ?? "");
    await expect(viewer.getByTestId("image-viewer-fit")).toHaveAttribute("aria-pressed", "true");
    await expect(viewer.getByTestId("image-viewer-track").locator('[aria-current=true]')).toHaveCount(1);
    await page.keyboard.press("Escape");
    await expect(viewer).toHaveCount(0);

    // The photo card on the list shows the same cover, with every
    // thumbnail size offered to the browser.
    await page.goto(list(`q=${run}&view=grid`));
    const thumb = page
      .locator(`[data-commodity-id="${id}"]`)
      .getByTestId("commodity-card-thumb");
    await expect(thumb).toHaveAttribute("data-state", "image");
    await expect(thumb.locator("img")).toHaveAttribute("srcset", /\/large\b.* 600w/);

    // Quick view stays open behind the gallery, including when its
    // properties have been scrolled and the list has an active query.
    await page.setViewportSize({ width: 390, height: 568 });
    const listUrl = page.url();
    await page.locator(`[data-commodity-id="${id}"]`).getByTestId("commodity-card-link").click();
    const sheet = page.getByTestId("commodity-detail-sheet");
    await expect(sheet).toBeVisible();
    const sheetUrl = page.url();
    const trigger = sheet.getByTestId("commodity-detail-cover");
    await trigger.focus();
    const properties = sheet.getByTestId("commodity-preview-properties");
    const scrollRegion = (await properties.count()) ? properties : sheet;
    const scrolled = await scrollRegion.evaluate((el) => {
      el.scrollTop = 42;
      return el.scrollTop;
    });
    await page.keyboard.press("Enter");
    await expect(viewer).toBeVisible();
    await expect(viewer.getByTestId("image-viewer-track").locator("button")).toHaveCount(2);
    await expect.poll(async () => (await box(photo)).bottom <= (await box(viewer.getByTestId("image-viewer-strip"))).top + 1).toBe(true);
    await page.keyboard.press("Escape");
    await expect(viewer).toHaveCount(0);
    await expect(trigger).toBeFocused();
    expect(page.url()).toBe(sheetUrl);
    expect(await scrollRegion.evaluate((el) => el.scrollTop)).toBe(scrolled);

    // The cover spans the panel instead of sitting in the header, and the
    // other photo waits as a thumbnail on its bottom edge, opening the
    // gallery on itself. View full details and Edit follow the photo.
    const header = sheet.getByTestId("commodity-preview-header");
    await expect(header.getByTestId("commodity-detail-thumb")).toHaveCount(0);
    await expect(header.getByTestId("commodity-detail-view-full")).toHaveCount(0);
    await scrollRegion.evaluate((el) => {
      el.scrollTop = 0;
    });
    const coverBox = await box(trigger);
    expect(coverBox.right - coverBox.left).toBeGreaterThan(300);
    const other = sheet.getByTestId("commodity-preview-photo");
    await expect(other).toHaveCount(1);
    await expect(other).toHaveAccessibleName("Open photo 2 of 2");
    const otherBox = await box(other);
    expect(otherBox.bottom).toBeLessThanOrEqual(coverBox.bottom);
    expect(otherBox.top).toBeGreaterThan(coverBox.top + (coverBox.bottom - coverBox.top) / 2);
    expect(otherBox.right - otherBox.left).toBeGreaterThanOrEqual(39);
    const viewFull = sheet.getByTestId("commodity-detail-view-full");
    expect((await box(viewFull)).top).toBeGreaterThanOrEqual(coverBox.bottom);
    // A click on the band beside the thumbnail still opens the cover.
    await page.mouse.click(otherBox.right + 40, (otherBox.top + otherBox.bottom) / 2);
    await expect(position).toHaveText("1 / 2");
    await page.keyboard.press("Escape");
    await expect(viewer).toHaveCount(0);
    // Once the photo scrolls away, the two buttons stay under the header.
    await scrollRegion.evaluate((el) => {
      el.scrollTop = el.scrollHeight;
    });
    await expect(viewFull).toBeInViewport({ ratio: 1 });
    await expect(sheet.getByTestId("commodity-detail-edit")).toBeInViewport({ ratio: 1 });
    await expect
      .poll(async () => Math.abs((await box(viewFull)).top - (await box(header)).bottom) < 24)
      .toBe(true);
    // Shift+Tab back up through the properties: each control the focus
    // reaches scrolls clear of the row instead of sliding under it.
    const actionRow = sheet.getByTestId("commodity-preview-actions");
    await sheet.getByTestId("commodity-quick-edit-notes").focus();
    for (let i = 0; i < 8; i++) {
      await page.keyboard.press(
        browserName === "webkit" && process.platform === "darwin" ? "Alt+Shift+Tab" : "Shift+Tab",
      );
      const focused = page.locator(":focus");
      if (await actionRow.evaluate((row) => row.contains(document.activeElement))) break;
      await expect
        .poll(async () => (await box(focused)).top >= (await box(actionRow)).bottom - 1)
        .toBe(true);
    }
    await other.focus();
    await page.keyboard.press("Enter");
    await expect(viewer).toBeVisible();
    await expect(position).toHaveText("2 / 2");
    await page.keyboard.press("Escape");
    await expect(viewer).toHaveCount(0);
    await expect(other).toBeFocused();
    await page.keyboard.press("Escape");
    await expect(sheet).toHaveCount(0);
    await expect(page).toHaveURL(listUrl);
  });
});

// cardsInFirstRow counts the item cards level with the first one.
async function cardsInFirstRow(page: Page): Promise<number> {
  return page.getByTestId("commodity-card").evaluateAll((els) => {
    const top = els[0]?.getBoundingClientRect().top ?? 0;
    return els.filter((el) => Math.abs(el.getBoundingClientRect().top - top) < 2).length;
  });
}

interface Box {
  left: number;
  right: number;
  top: number;
  bottom: number;
}

async function box(locator: Locator): Promise<Box> {
  const b = await locator.boundingBox();
  if (!b) throw new Error("element has no bounding box");
  return { left: b.x, right: b.x + b.width, top: b.y, bottom: b.y + b.height };
}

// uploadPhotos attaches `count` photos to the open item through the Files
// tab. Each copy gets trailing bytes unique to the run, so the upload
// dialog does not offer to reuse a file it has already seen.
async function uploadPhotos(page: Page, run: string, count: number): Promise<void> {
  const image = fs.readFileSync(path.join("fixtures", "files", "image.jpg"));
  await page.getByTestId("commodity-files-upload-zone").click();
  await expect(page.getByTestId("files-upload-dialog")).toBeVisible();
  // A PDF in the Images category must not add a photo to the count or strip.
  await page.getByTestId("files-upload-input").setInputFiles([
    ...Array.from({ length: count }, (_, i) => ({
      name: `photo-${i + 1}-${run}.jpg`,
      mimeType: "image/jpeg",
      buffer: Buffer.concat([image, Buffer.from(`e2e ${run} ${i}`)]),
    })),
    {
      name: `invoice-${run}.pdf`,
      mimeType: "application/pdf",
      buffer: Buffer.concat([
        fs.readFileSync(path.join("fixtures", "files", "invoice.pdf")),
        Buffer.from(`e2e ${run}`),
      ]),
    },
  ]);
  await page.getByTestId("files-upload-next").click();
  const rows = page.locator('[data-testid^="files-upload-metadata-item-"]');
  await expect(rows).toHaveCount(count + 1);
  for (let i = 0; i <= count; i += 1) {
    await rows
      .nth(i)
      .locator('[data-testid^="files-upload-meta-category-"]')
      .selectOption("images");
  }
  await page.getByTestId("files-upload-start").click();
  await expect(page.getByTestId("files-upload-close")).toBeEnabled({ timeout: 30_000 });
  await expect(
    page.locator('[data-testid^="files-upload-progress-item-"][data-status="failed"]'),
  ).toHaveCount(0);
  await page.getByTestId("files-upload-close").click();
  await expect(page.getByTestId("files-upload-dialog")).toHaveCount(0);
}
