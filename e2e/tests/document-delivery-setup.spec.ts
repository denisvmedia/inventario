import { randomUUID } from "node:crypto";
import { expect, request as playwrightRequest } from "@playwright/test";

import { test } from "../fixtures/app-fixture.js";
import { BASE_URL } from "../setup/urls.js";
import { TEST_CREDENTIALS } from "./includes/auth.js";
import {
  extractApiAuth,
  resolveActiveGroup,
} from "./includes/commodities-api.js";

test("sets up a group delivery token and delivers a document", async ({
  page,
  request,
}) => {
  const auth = await extractApiAuth(page);
  const group = await resolveActiveGroup(request, auth);
  const headers = {
    Authorization: `Bearer ${auth.accessToken}`,
    "X-CSRF-Token": auth.csrfToken,
  };
  const script = await playwrightRequest.newContext({ baseURL: BASE_URL });
  const groupAPI = `/api/v1/g/${encodeURIComponent(group.slug)}`;
  let tokenId: string | undefined;
  let draftId: string | undefined;
  let sessionId: string | undefined;

  try {
    await page.goto(`/groups/${group.id}/settings?section=documents`);
    const setup = page.getByTestId("group-section-document-delivery");
    const webhook = await setup
      .getByRole("textbox", { name: "Webhook URL" })
      .inputValue();
    expect(new URL(webhook).pathname).toBe(`${groupAPI}/intake`);
    const assetParameter = setup.getByRole("row").filter({
      has: page.getByText("asset_id", { exact: true }),
    });
    await expect(assetParameter).toContainText('get_cf_value("Inventario asset ID", "")');

    await setup.getByRole("button", { name: "Create delivery token" }).click();
    const dialog = page.getByRole("dialog");
    await dialog
      .getByTestId("api-token-password")
      .fill(TEST_CREDENTIALS.password);
    const minted = page.waitForResponse(
      (response) =>
        new URL(response.url()).pathname === "/api/v1/users/me/api-tokens" &&
        response.request().method() === "POST",
    );
    await dialog.getByTestId("api-token-create-submit").click();
    const mintResponse = await minted;
    expect(mintResponse.status()).toBe(201);
    const { token } = (await mintResponse.json()) as {
      token: { id: string; scope: string; group_id: string };
    };
    tokenId = token.id;
    expect(token).toMatchObject({ scope: "intake", group_id: group.id });
    const authorization = await dialog
      .getByTestId("api-token-secret")
      .inputValue();

    await dialog.getByTestId("api-token-reveal-done").click();
    await expect(dialog).toBeHidden();
    await expect(
      setup.getByRole("textbox", { name: "Authorization header value" }),
    ).toHaveValue("Bearer <token>");

    const delivered = await script.post(webhook, {
      headers: { Authorization: authorization },
      data: {
        title: "Test invoice from the delivery setup",
        source_system: "paperless-ngx",
        document_id: randomUUID(),
      },
    });
    expect(delivered.status()).toBe(201);
    const { data } = (await delivered.json()) as {
      data: { attributes: { draft_id: string; session_id: string; state: string } };
    };
    draftId = data.attributes.draft_id;
    sessionId = data.attributes.session_id;
    expect(data.attributes.state).toBe("draft");
    expect(draftId).toBeTruthy();
    expect(sessionId).toBeTruthy();

    const batches = page.waitForResponse(
      (response) =>
        new URL(response.url()).pathname === `${groupAPI}/intake/sessions` &&
        new URL(response.url()).searchParams.get("batches_only") === "true",
    );
    await page.goto(`/g/${encodeURIComponent(group.slug)}/commodities`);
    const batchResponse = await batches;
    expect(batchResponse.ok()).toBe(true);
    const { data: sessions } = (await batchResponse.json()) as {
      data: Array<{ id: string }>;
    };
    expect(sessions.map((session) => session.id)).not.toContain(sessionId);
    await expect(page.getByTestId(`intake-row-${sessionId}`)).toHaveCount(0);

    const denied = await script.get(`${groupAPI}/commodities`, {
      headers: { Authorization: authorization },
    });
    expect(denied.status()).toBe(403);
  } finally {
    try {
      if (draftId)
        await request.delete(`${groupAPI}/drafts/${draftId}`, { headers });
      if (sessionId) {
        const deleted = await request.delete(
          `${groupAPI}/intake/sessions/${sessionId}`,
          { headers },
        );
        expect(deleted.status()).toBe(204);
      }
    } finally {
      const cleanup: Promise<unknown>[] = [script.dispose()];
      if (tokenId) {
        cleanup.push(
          request.delete(`/api/v1/users/me/api-tokens/${tokenId}`, { headers }),
        );
      }
      await Promise.all(cleanup);
    }
  }
});
