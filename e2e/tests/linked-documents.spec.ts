import { randomInt } from "node:crypto";
import { expect } from "@playwright/test";

import { test } from "../fixtures/app-fixture.js";
import {
  createCommodityViaAPI,
  deleteCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  purgeTrashedCommodityViaAPI,
  resolveActiveGroup,
} from "./includes/commodities-api.js";

test("shares an external document between items and keeps the remaining link", async ({
  page,
  request,
}) => {
  const auth = await extractApiAuth(page);
  const group = await resolveActiveGroup(request, auth);
  const { areaId } = await ensureLocationAndArea(request, auth, group.slug);
  const number = randomInt(100_000, 1_000_000_000);
  const itemIds: string[] = [];
  const itemURL = (id: string) =>
    `/g/${encodeURIComponent(group.slug)}/commodities/${id}`;
  const paperlessURL = `https://paperless.example.com/documents/${number}/`;
  const title = "Shared hardware invoice";
  const links = page.getByTestId("linked-documents");

  async function create(name: string) {
    const { id } = await createCommodityViaAPI(
      request,
      auth,
      group.slug,
      { areaId, name },
      group.groupCurrency,
    );
    itemIds.push(id);
    return id;
  }

  async function open(id: string) {
    await page.goto(itemURL(id));
    await page.getByTestId("commodity-detail-tab-files").click();
  }

  async function link(address: string, existing: boolean) {
    await links.getByRole("button", { name: "Link a document" }).click();
    const dialog = page.getByRole("dialog");
    await dialog.getByLabel("Document address").fill(address);
    if (existing) {
      await expect(dialog.getByText(/already linked to 1 item/)).toBeVisible();
    } else {
      await expect(
        dialog.getByText(`Paperless-ngx document ${number}`),
      ).toBeVisible();
      await dialog.getByLabel("Title (optional)").fill(title);
    }
    await dialog.getByRole("button", { name: "Link a document" }).click();
    await expect(
      links.getByRole("link", { name: new RegExp(title) }),
    ).toHaveAttribute("href", paperlessURL);
  }

  const drill = `Test drill ${number}`;
  const saw = `Test saw ${number}`;
  try {
    const first = await create(drill);
    const second = await create(saw);
    await open(first);
    await link(`${paperlessURL}details`, false);
    await open(second);
    await link(`${paperlessURL}notes`, true);
    await expect(links.getByRole("link", { name: drill })).toHaveAttribute(
      "href",
      itemURL(first),
    );

    await open(first);
    await expect(links.getByRole("link", { name: saw })).toHaveAttribute(
      "href",
      itemURL(second),
    );
    await links.getByRole("button", { name: `Actions for ${title}` }).click();
    await page.getByRole("menuitem", { name: "Remove link" }).click();
    await page
      .getByRole("dialog")
      .getByRole("button", { name: "Remove link" })
      .click();
    await expect(links.getByTestId("linked-document-row")).toHaveCount(0);

    await open(second);
    await expect(
      links.getByRole("link", { name: new RegExp(title) }),
    ).toBeVisible();
    await expect(links.getByText("Also on")).toHaveCount(0);

    await deleteCommodityViaAPI(request, auth, group.slug, second);
    await page.goto(`/g/${encodeURIComponent(group.slug)}/trash`);
    await page
      .getByTestId(`trash-item-${second}`)
      .getByRole("button", { name: "Linked documents" })
      .click();
    const trashed = page.getByRole("dialog").getByTestId("linked-documents");
    await expect(
      trashed.getByRole("link", { name: new RegExp(title) }),
    ).toBeVisible();
    await expect(
      trashed.getByRole("button", { name: /Link a document|Actions for/ }),
    ).toHaveCount(0);
  } finally {
    for (const id of itemIds) {
      await deleteCommodityViaAPI(request, auth, group.slug, id);
      await purgeTrashedCommodityViaAPI(request, auth, group.slug, id);
    }
  }
});
