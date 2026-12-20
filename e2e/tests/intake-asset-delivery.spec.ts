import { randomInt } from "node:crypto";
import fs from "node:fs";
import { expect, request as playwrightRequest } from "@playwright/test";

import { test } from "../fixtures/app-fixture.js";
import { BASE_URL } from "../setup/urls.js";
import { TEST_CREDENTIALS } from "./includes/auth.js";
import {
  authHeaders,
  createCommodityViaAPI,
  deleteCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  getCommodityViaAPI,
  purgeTrashedCommodityViaAPI,
  resolveActiveGroup,
} from "./includes/commodities-api.js";

test("delivers a warranty to the Files tab of an existing asset", async ({
  page,
  request,
}) => {
  const auth = await extractApiAuth(page);
  const headers = authHeaders(auth);
  const group = await resolveActiveGroup(request, auth);
  const { areaId } = await ensureLocationAndArea(request, auth, group.slug);
  const api = `/api/v1/g/${encodeURIComponent(group.slug)}`;
  const run = randomInt(100_000, 1_000_000_000);
  const item = await createCommodityViaAPI(
    request,
    auth,
    group.slug,
    { name: `Warranty test item ${run}`, areaId },
    group.groupCurrency,
  );
  const script = await playwrightRequest.newContext({ baseURL: BASE_URL });
  let tokenId: string | undefined;
  try {
    const data = await getCommodityViaAPI(request, auth, group.slug, item.id);
    expect(typeof data.asset_number).toBe("number");
    const assetID = `A-${String(data.asset_number).padStart(4, "0")}`;
    const minted = await request.post("/api/v1/users/me/api-tokens", {
      headers,
      data: {
        name: `e2e asset delivery ${run}`,
        scope: "intake",
        group_id: group.id,
        current_password: TEST_CREDENTIALS.password,
      },
    });
    expect(minted.status()).toBe(201);
    const credentials = (await minted.json()) as {
      token: { id: string };
      secret: string;
    };
    tokenId = credentials.token.id;
    const sourceURL = `https://paperless.example.com/documents/${run}/`;
    const delivery = await script.post(`${api}/intake`, {
      headers: { Authorization: `Bearer ${credentials.secret}` },
      multipart: {
        title: "Paperless warranty",
        source_system: "paperless-ngx",
        document_id: String(run),
        source_url: sourceURL,
        asset_id: assetID,
        document_type: "warranty",
        file: {
          name: "Paperless warranty.pdf",
          mimeType: "application/pdf",
          buffer: fs.readFileSync("fixtures/files/invoice.pdf"),
        },
      },
    });
    expect(delivery.status()).toBe(201);
    const { data: delivered } = await delivery.json();
    expect(delivered.attributes).toMatchObject({
      commodity_id: item.id,
      state: "item",
      delivery: "created",
    });

    await page.goto(`/g/${encodeURIComponent(group.slug)}/commodities/${item.id}`);
    await expect(page.getByTestId("commodity-detail-source")).toHaveCount(0);
    await page.getByTestId("commodity-detail-tab-files").click();
    const files = page.getByTestId("commodity-detail-files");
    const linked = page.getByTestId("linked-documents");
    await expect(
      linked.getByRole("link", { name: "Paperless warranty (opens in a new tab)", exact: true }),
    ).toHaveAttribute("href", sourceURL);
    await files.getByText("Paperless warranty", { exact: true }).click();
    const details = page.getByTestId("file-detail-sheet");
    await expect(details.getByTestId("file-detail-tag-chip-warranty")).toBeVisible();
  } finally {
    await script.dispose();
    if (tokenId) {
      await request.delete(`/api/v1/users/me/api-tokens/${encodeURIComponent(tokenId)}`, { headers });
    }
    await deleteCommodityViaAPI(request, auth, group.slug, item.id);
    await purgeTrashedCommodityViaAPI(request, auth, group.slug, item.id);
  }
});
