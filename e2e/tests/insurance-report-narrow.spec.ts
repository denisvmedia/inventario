/**
 * The insurance report on phone widths: the Print button keeps its name
 * when only its icon shows (#3292), and the sheet reflows its header and
 * amounts instead of clipping them (#3293). The checks look inside the
 * sheet, which clips its children, as well as at the document width.
 */
import AxeBuilder from "@axe-core/playwright";
import {
  expect,
  type APIRequestContext,
  type Locator,
  type Page,
} from "@playwright/test";

import { test } from "../fixtures/app-fixture.js";
import {
  type ApiAuth,
  authHeaders,
  createAreaViaAPI,
  createCommodityViaAPI,
  deleteAreaViaAPI,
  deleteCommodityViaAPI,
  extractApiAuth,
  purgeTrashedCommodityViaAPI,
  resolveActiveGroup,
} from "./includes/commodities-api.js";

const LANGUAGES = ["en", "cs", "ru"] as const;
type Language = (typeof LANGUAGES)[number];

// Dates and amounts follow the browser's locale (frontend/src/lib/intl.ts),
// so each language runs in a browser set to it.
const BROWSER_LOCALE: Record<Language, string> = {
  en: "en-US",
  cs: "cs-CZ",
  ru: "ru-RU",
};

const PRINT_NAME: Record<Language, string> = {
  en: "Print / Save PDF",
  cs: "Tisk / Uložit PDF",
  ru: "Печать / Сохранить PDF",
};

interface Seeded {
  slug: string;
  currency: string;
  locationId: string;
  areaId: string;
  grinderId: string;
  longId: string;
  cleanup: () => Promise<void>;
}

// A location with a long name holding an ordinary item (the issue's coffee
// grinder) and one with a long name and amounts in the millions, so the
// location totals have as many digits as 9,999,999.99.
async function seed(page: Page, request: APIRequestContext): Promise<Seeded> {
  const auth: ApiAuth = await extractApiAuth(page);
  const { slug, groupCurrency } = await resolveActiveGroup(request, auth);
  const suffix = `${Date.now()}-${Math.random().toString(36).slice(2, 6)}`;
  const base = `/api/v1/g/${encodeURIComponent(slug)}`;
  const created = await request.post(`${base}/locations`, {
    headers: authHeaders(auth),
    data: {
      data: {
        type: "locations",
        attributes: {
          name: `Склад на Виноградах, долгосрочное хранение ${suffix}`,
          address: "Vinohradská 1, Praha",
        },
      },
    },
  });
  expect(created.ok(), await created.text()).toBe(true);
  const locationId = (await created.json()).data.id as string;
  const area = await createAreaViaAPI(
    request,
    auth,
    slug,
    locationId,
    "Кладовая под лестницей",
  );
  const grinder = await createCommodityViaAPI(
    request,
    auth,
    slug,
    {
      name: "Coffee grinder",
      areaId: area.id,
      originalPrice: 120,
      currentPrice: 85,
    },
    groupCurrency,
  );
  const long = await createCommodityViaAPI(
    request,
    auth,
    slug,
    {
      name: "Профессиональная эспрессо-машина с двойным бойлером и встроенной кофемолкой",
      areaId: area.id,
      originalPrice: 9876543.21,
      currentPrice: 8765432.1,
      serialNumber: "SN-2026-0000-1111-2222-3333-4444",
    },
    groupCurrency,
  );
  return {
    slug,
    currency: groupCurrency,
    locationId,
    areaId: area.id,
    grinderId: grinder.id,
    longId: long.id,
    cleanup: async () => {
      for (const id of [grinder.id, long.id]) {
        await deleteCommodityViaAPI(request, auth, slug, id).catch(() => {});
        await purgeTrashedCommodityViaAPI(request, auth, slug, id).catch(
          () => {},
        );
      }
      await deleteAreaViaAPI(request, auth, slug, area.id).catch(() => {});
      await request
        .delete(`${base}/locations/${encodeURIComponent(locationId)}`, {
          headers: authHeaders(auth),
        })
        .catch(() => {});
    },
  };
}

// Show the report in the given language: the app takes it from the group
// settings once signed in.
async function useLanguage(page: Page, language: Language) {
  await page.addInitScript(
    (lng) => localStorage.setItem("inventario-language", lng),
    language,
  );
  await page.route("**/api/v1/g/*/settings", async (route) => {
    const response = await route.fetch();
    const json = { ...(await response.json()), appearanceLanguage: language };
    await route.fulfill({ response, json });
  });
}

// Nothing in the sheet may cross its edges, and no text may run past the box
// that holds it: the sheet clips, so a document without a horizontal
// scrollbar proves nothing. The header band bleeds into the sheet's padding
// on purpose, so only boxes that hold text themselves are checked for
// overflow.
async function expectNothingClipped(sheet: Locator) {
  await expect
    .poll(() =>
      sheet.evaluate((root) => {
        const box = root.getBoundingClientRect();
        const found: string[] = [];
        if (root.scrollWidth > root.clientWidth) {
          found.push(
            `sheet scrollWidth ${root.scrollWidth} > clientWidth ${root.clientWidth}`,
          );
        }
        for (const el of Array.from(root.querySelectorAll("*"))) {
          const rect = el.getBoundingClientRect();
          if (rect.width === 0 && rect.height === 0) continue;
          const text = (el.textContent ?? "").trim().slice(0, 50);
          if (rect.left < box.left - 1 || rect.right > box.right + 1) {
            found.push(
              `${el.tagName} "${text}" spans ${Math.round(rect.left)}..${Math.round(rect.right)}`,
            );
          } else if (
            el instanceof HTMLElement &&
            el.clientWidth > 0 &&
            getComputedStyle(el).display !== "inline" &&
            Array.from(el.childNodes).some(
              (n) => n.nodeType === Node.TEXT_NODE && n.textContent!.trim(),
            ) &&
            el.scrollWidth > el.clientWidth + 1
          ) {
            found.push(
              `${el.tagName} "${text}" scrolls ${el.scrollWidth} > ${el.clientWidth}`,
            );
          }
        }
        return found;
      }),
    )
    .toEqual([]);
}

// An amount with its currency, as the browser's locale writes it.
function formatAmount(page: Page, currency: string, amount: number) {
  return page.evaluate(
    ([cur, value]) =>
      new Intl.NumberFormat(navigator.language, {
        style: "currency",
        currency: cur,
      }).format(value),
    [currency, amount] as [string, number],
  );
}

// Every place the report shows an amount keeps it on one line: a total
// broken after "CZK 1,234,6" reads as a smaller number.
async function expectAmountsOnOneLine(
  page: Page,
  report: Locator,
  amounts: number[],
  currency: string,
) {
  const texts = await Promise.all(
    amounts.map((amount) => formatAmount(page, currency, amount)),
  );
  await expect
    .poll(() =>
      report.evaluate((root, wanted) => {
        const found: string[] = [];
        for (const text of wanted) {
          let seen = 0;
          const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
          for (let node = walker.nextNode(); node; node = walker.nextNode()) {
            const at = node.textContent!.indexOf(text);
            if (at < 0) continue;
            seen += 1;
            const range = document.createRange();
            range.setStart(node, at);
            range.setEnd(node, at + text.length);
            const lines = range.getClientRects().length;
            if (lines !== 1) found.push(`"${text}" takes ${lines} lines`);
          }
          if (seen === 0) found.push(`"${text}" is missing`);
        }
        return found;
      }, texts),
    )
    .toEqual([]);
}

// The full date, and each amount with its currency, as the browser's locale
// writes them.
async function expectReadable(
  page: Page,
  report: Locator,
  amounts: number[],
  currency: string,
) {
  const date = await page.evaluate(() =>
    new Intl.DateTimeFormat(navigator.language, { dateStyle: "long" }).format(
      new Date(),
    ),
  );
  await expect(report.getByTestId("report-generated")).toContainText(date);
  for (const amount of amounts) {
    await expect(report).toContainText(
      await formatAmount(page, currency, amount),
    );
  }
}

test.describe("Insurance report on narrow screens (#3293)", () => {
  for (const language of LANGUAGES) {
    test.describe(language, () => {
      test.use({ locale: BROWSER_LOCALE[language] });
      test(`${language}: item and location reports fit phones, tablets, desktops and A4`, async ({
        page,
        request,
      }) => {
        const data = await seed(page, request);
        try {
          await useLanguage(page, language);
          const sheet = page.getByTestId("insurance-report-sheet");
          const reportUrl = `/g/${encodeURIComponent(data.slug)}/reports/insurance`;
          const views = [
            {
              url: `${reportUrl}?mode=item&item=${data.grinderId}`,
              testId: "report-item",
              amounts: [120, 85],
            },
            {
              url: `${reportUrl}?mode=item&item=${data.longId}`,
              testId: "report-item",
              amounts: [9876543.21, 8765432.1],
            },
            {
              url: `${reportUrl}?mode=location&location=${data.locationId}`,
              testId: "report-location",
              amounts: [120, 85, 9876543.21, 8765432.1, 9876663.21, 8765517.1],
            },
          ];
          for (const view of views) {
            await page.goto(view.url);
            const report = page.getByTestId(view.testId);
            // 768 px opens the sidebar, which leaves the sheet narrower
            // than on a 700 px screen without it.
            for (const width of [390, 360, 320, 700, 768, 1280]) {
              await page.setViewportSize({ width, height: 844 });
              await expect(report).toBeVisible();
              await expect(
                page.getByTestId("insurance-report-print"),
              ).toBeEnabled();
              await expectReadable(page, report, view.amounts, data.currency);
              await expectAmountsOnOneLine(
                page,
                report,
                view.amounts,
                data.currency,
              );
              await expectNothingClipped(sheet);
              expect(
                await page.evaluate(() => document.documentElement.scrollWidth),
              ).toBeLessThanOrEqual(width);
            }

            // A4 portrait with the default margins leaves about 718 CSS px.
            await page.setViewportSize({ width: 718, height: 1000 });
            await page.emulateMedia({ media: "print" });
            await expect(
              page.getByTestId("insurance-report-toolbar"),
            ).toBeHidden();
            await expectReadable(page, report, view.amounts, data.currency);
            await expectAmountsOnOneLine(
              page,
              report,
              view.amounts,
              data.currency,
            );
            await expectNothingClipped(sheet);
            // On paper the band keeps the sheet's 40 px inset rather than
            // bleeding, as before.
            const band = report.locator(":scope > div").first();
            const [bandLeft, sheetLeft] = await Promise.all([
              band.evaluate((el) => el.getBoundingClientRect().left),
              sheet.evaluate((el) => el.getBoundingClientRect().left),
            ]);
            expect(Math.round(bandLeft - sheetLeft)).toBe(40);
            // Paper keeps the wide layout: the date beside the title and the
            // location totals in one row.
            const top = (locator: Locator) =>
              locator.evaluate((el) => el.getBoundingClientRect().top);
            const titleBottom = await report
              .locator("h1")
              .evaluate((el) => el.getBoundingClientRect().bottom);
            expect(
              await top(report.getByTestId("report-generated")),
            ).toBeLessThan(titleBottom);
            if (view.testId === "report-location") {
              const [purchaseTop, valueTop] = await Promise.all([
                top(report.getByTestId("report-location-total-purchase")),
                top(report.getByTestId("report-location-total-value")),
              ]);
              expect(Math.abs(purchaseTop - valueTop)).toBeLessThan(1);
            }
            await page.emulateMedia({ media: "screen" });
          }
        } finally {
          await data.cleanup();
        }
      });
    });
  }
});

test.describe("Insurance report Print button on phones (#3292)", () => {
  for (const language of LANGUAGES) {
    test.describe(language, () => {
      test.use({ locale: BROWSER_LOCALE[language] });
      test(`${language}: named, keyboard-operable and clean for axe in both modes`, async ({
        page,
        request,
      }) => {
        const data = await seed(page, request);
        try {
          await useLanguage(page, language);
          await page.addInitScript(() => {
            (window as unknown as { printed: number }).printed = 0;
            window.print = () => {
              (window as unknown as { printed: number }).printed += 1;
            };
          });
          const reportUrl = `/g/${encodeURIComponent(data.slug)}/reports/insurance`;
          for (const url of [
            `${reportUrl}?mode=item&item=${data.grinderId}`,
            `${reportUrl}?mode=location&location=${data.locationId}`,
          ]) {
            for (const width of [390, 320, 1280]) {
              await page.setViewportSize({ width, height: 844 });
              await page.goto(url);
              const print = page.getByRole("button", {
                name: PRINT_NAME[language],
                exact: true,
              });
              await expect(print).toBeVisible();
              await expect(print).toBeEnabled();
              await expect(print).toHaveAttribute(
                "data-testid",
                "insurance-report-print",
              );

              const results = await new AxeBuilder({ page })
                .include('[data-testid="page-insurance-report"]')
                .withRules(["button-name"])
                .analyze();
              expect(results.violations).toEqual([]);

              const before = await page.evaluate(
                () => (window as unknown as { printed: number }).printed,
              );
              await print.focus();
              await page.keyboard.press("Enter");
              await expect
                .poll(() =>
                  page.evaluate(
                    () => (window as unknown as { printed: number }).printed,
                  ),
                )
                .toBe(before + 1);
            }
          }
        } finally {
          await data.cleanup();
        }
      });
    });
  }
});
