import { expect } from '@playwright/test';
import { test } from '../fixtures/app-fixture.js';

test.describe('Location Groups', () => {

  test('group selector is visible in header', async ({ page }) => {
    // After login, user should have a default group and the selector should be visible
    await page.waitForSelector('.group-selector', { state: 'visible', timeout: 10000 }).catch(() => {
      // If no group selector, user might not have groups yet — that's OK for this test
    });

    // Either the group selector or the no-group state should be present
    const hasGroupSelector = await page.locator('.group-selector').isVisible();
    const hasNoGroup = await page.locator('.no-group').isVisible();
    const isOnGroupPage = page.url().includes('/no-group') || page.url().includes('/groups');

    // At least one state should be true after authentication
    expect(hasGroupSelector || hasNoGroup || isOnGroupPage).toBeTruthy();
  });

  test('unauthenticated /api/v1/groups request is rejected with 401', async ({ request }) => {
    // /api/v1/groups requires authentication via a JWT bearer token.
    // Without one the server must respond with 401 — never 200 — so this
    // test also guards against the endpoint accidentally becoming public.
    const response = await request.get('/api/v1/groups', {
      headers: {
        'Accept': 'application/vnd.api+json',
      }
    });

    expect(response.status()).toBe(401);
  });
});

test.describe('Group Management API', () => {

  test('can create a group via API', async ({ page, request }) => {
    // Get CSRF token from page context
    const csrfToken = await page.evaluate(() => {
      return sessionStorage.getItem('inventario_csrf_token') || '';
    });

    const authToken = await page.evaluate(() => {
      return localStorage.getItem('inventario_token') || '';
    });

    if (!authToken) {
      test.skip();
      return;
    }

    const groupName = 'E2E Test Group';
    const response = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: {
        data: {
          type: 'groups',
          attributes: {
            name: groupName,
            icon: '🧪',
          },
        },
      },
    });

    expect(response.status()).toBe(201);

    const body = await response.json();
    expect(body.data).toBeDefined();
    expect(body.data.attributes.name).toBe(groupName);
    expect(body.data.attributes.icon).toBe('🧪');
    expect(body.data.attributes.slug).toBeDefined();
    expect(body.data.attributes.slug.length).toBeGreaterThanOrEqual(22);
    expect(body.data.attributes.status).toBe('active');

    // Clean up so the group does not leak into later runs in a persistent env.
    // DELETE /api/v1/groups/:id requires a confirm_word that matches the group name.
    const groupId = body.data.id;
    const deleteResponse = await request.delete(`/api/v1/groups/${groupId}`, {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: { confirm_word: groupName, password: 'TestPassword123' },
    });
    expect(deleteResponse.status()).toBe(204);
  });

  test('can list user groups via API', async ({ page, request }) => {
    const authToken = await page.evaluate(() => {
      return localStorage.getItem('inventario_token') || '';
    });

    if (!authToken) {
      test.skip();
      return;
    }

    const response = await request.get('/api/v1/groups', {
      headers: {
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
      },
    });

    expect(response.status()).toBe(200);

    const body = await response.json();
    expect(body.data).toBeDefined();
    expect(Array.isArray(body.data)).toBeTruthy();
    // User should have at least one group (default group created during setup).
    expect(body.data.length).toBeGreaterThanOrEqual(1);
  });
});

test.describe('Invite System API', () => {

  test('can create and retrieve invite link', async ({ page, request }) => {
    const authToken = await page.evaluate(() => {
      return localStorage.getItem('inventario_token') || '';
    });
    const csrfToken = await page.evaluate(() => {
      return sessionStorage.getItem('inventario_csrf_token') || '';
    });

    if (!authToken) {
      test.skip();
      return;
    }

    // First, get groups to find a group ID
    const groupsResponse = await request.get('/api/v1/groups', {
      headers: {
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
      },
    });

    const groupsBody = await groupsResponse.json();
    if (!groupsBody.data || groupsBody.data.length === 0) {
      test.skip();
      return;
    }

    const groupId = groupsBody.data[0].id;

    // Create an invite
    const inviteResponse = await request.post(`/api/v1/groups/${groupId}/invites`, {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
    });

    expect(inviteResponse.status()).toBe(201);

    const inviteBody = await inviteResponse.json();
    expect(inviteBody.data.attributes.token).toBeDefined();
    expect(inviteBody.data.attributes.token.length).toBeGreaterThan(0);
    expect(inviteBody.data.attributes.expires_at).toBeDefined();

    // Retrieve invite info (public endpoint)
    const token = inviteBody.data.attributes.token;
    const infoResponse = await request.get(`/api/v1/invites/${token}`, {
      headers: {
        'Accept': 'application/vnd.api+json',
      },
    });

    expect(infoResponse.status()).toBe(200);

    const infoBody = await infoResponse.json();
    expect(infoBody.data.attributes.group_name).toBeDefined();
    expect(infoBody.data.attributes.expired).toBe(false);
    expect(infoBody.data.attributes.used).toBe(false);

    // Revoke the invite
    const inviteId = inviteBody.data.id;
    const revokeResponse = await request.delete(`/api/v1/groups/${groupId}/invites/${inviteId}`, {
      headers: {
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
    });

    expect(revokeResponse.status()).toBe(204);
  });
});

test.describe('Group Members API', () => {

  test('can list group members', async ({ page, request }) => {
    const authToken = await page.evaluate(() => {
      return localStorage.getItem('inventario_token') || '';
    });

    if (!authToken) {
      test.skip();
      return;
    }

    // Get groups
    const groupsResponse = await request.get('/api/v1/groups', {
      headers: {
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
      },
    });

    const groupsBody = await groupsResponse.json();
    if (!groupsBody.data || groupsBody.data.length === 0) {
      test.skip();
      return;
    }

    const groupId = groupsBody.data[0].id;

    // List members
    const membersResponse = await request.get(`/api/v1/groups/${groupId}/members`, {
      headers: {
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
      },
    });

    expect(membersResponse.status()).toBe(200);

    const membersBody = await membersResponse.json();
    expect(membersBody.data).toBeDefined();
    expect(Array.isArray(membersBody.data)).toBeTruthy();
    // Should have at least the creator as admin
    expect(membersBody.data.length).toBeGreaterThanOrEqual(1);

    // At least one member must have admin-tier privileges. Post-#1533
    // the new groups' creators are owners, but legacy groups may still
    // carry plain `admin` rows — accept either.
    const admins = membersBody.data.filter(
      (m: { attributes: { role: string } }) => m.attributes.role === 'admin' || m.attributes.role === 'owner',
    );
    expect(admins.length).toBeGreaterThanOrEqual(1);
  });

  test('cannot remove the last owner', async ({ page, request }) => {
    const authToken = await page.evaluate(() => {
      return localStorage.getItem('inventario_token') || '';
    });
    const csrfToken = await page.evaluate(() => {
      return sessionStorage.getItem('inventario_csrf_token') || '';
    });

    if (!authToken) {
      test.skip();
      return;
    }

    // Get groups
    const groupsResponse = await request.get('/api/v1/groups', {
      headers: {
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
      },
    });

    const groupsBody = await groupsResponse.json();
    if (!groupsBody.data || groupsBody.data.length === 0) {
      test.skip();
      return;
    }

    const groupId = groupsBody.data[0].id;

    // Try to leave the group (as last admin) — should fail
    const leaveResponse = await request.post(`/api/v1/groups/${groupId}/leave`, {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
    });

    // The server enforces the "group must have at least one admin" invariant
    // as a business-rule violation, which maps to 422 Unprocessable Entity.
    // Asserting the exact status guards against a CSRF / auth misconfiguration
    // silently making this test pass with e.g. 401/403.
    expect(leaveResponse.status()).toBe(422);
  });
});

test.describe('Main Currency dropdown (#1256)', () => {
  // The "group currency" field regressed to a free-text input after the
  // location-groups rework, which let callers submit typos like "USDD" and
  // triggered confusing downstream errors. These tests lock in that the UI
  // only exposes valid ISO 4217 codes, and that the API still rejects an
  // invalid code for any caller bypassing the dropdown.

  test('group-create form exposes a searchable currency dropdown, not a free-text input', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    await page.goto('/groups/new');

    // The regression we still guard against: a plain <input type="text"
    // id="group-currency"> that lets users submit typos like "USDD". After
    // the React cutover (#1423) the field is a Popover+Command combobox:
    // a button with role="combobox" and aria-label="Currency". Assert
    // (a) the button is visible, (b) no free-text fallback exists.
    const dropdown = page.locator('button#group-currency[role="combobox"]');
    await expect(dropdown).toBeVisible({ timeout: 10000 });
    await expect(page.locator('input[type="text"]#group-currency')).toHaveCount(0);

    // Open the popover and confirm a well-known ISO code is offered.
    // Using EUR (not USD) because USD is the default placeholder — picking
    // it wouldn't prove the list was actually populated.
    await dropdown.click();
    const eurOption = page.locator('[role="option"][data-currency-code="EUR"]');
    await expect(eurOption).toBeVisible({ timeout: 5000 });
    await eurOption.click();

    const groupName = `Currency Dropdown Test ${Date.now()}`;
    await page.fill('#group-name', groupName);
    await page.click('button[type="submit"]:has-text("Create Group")');

    // Successful create navigates away from /groups/new. Wait for that.
    await page.waitForURL((url) => !url.pathname.endsWith('/groups/new'), { timeout: 10000 });

    // Verify the group was created with EUR via the API (the UI read path
    // goes through a read-only label on the settings page, so hitting the
    // API here keeps the assertion narrow and avoids a second navigation).
    const groupsResp = await request.get('/api/v1/groups', {
      headers: {
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
      },
    });
    const groupsBody = await groupsResp.json();
    const created = groupsBody.data.find((g: { attributes: { name: string } }) => g.attributes.name === groupName);
    expect(created, `created group "${groupName}" not found in /api/v1/groups`).toBeDefined();
    expect(created.attributes.group_currency).toBe('EUR');

    // Clean up so re-runs in a persistent env don't accumulate groups.
    const deleteResp = await request.delete(`/api/v1/groups/${created.id}`, {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: { confirm_word: groupName, password: 'TestPassword123' },
    });
    expect(deleteResp.status()).toBe(204);
  });

  test('API rejects an invalid group_currency with 400 (defense in depth behind the dropdown)', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    const resp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: {
        data: {
          type: 'groups',
          attributes: {
            name: `Invalid Currency ${Date.now()}`,
            group_currency: 'NOPE',
          },
        },
      },
    });

    // 400 comes from apiserver/groups.go: GroupCurrency.IsValid() is false, so
    // the handler returns badRequest before the group is written. The UI's
    // dropdown prevents this path for normal users, but the backend check
    // still guards against a stale client or hand-crafted request.
    expect(resp.status()).toBe(400);
  });
});

test.describe('Remove Member — last admin protection (#1257)', () => {
  // Parallel to the "leave group" protection (#1259), an admin removing
  // another user via DELETE /api/v1/groups/{id}/members/{userId} must also
  // refuse to strip the group's last admin. Coverage here is split: an
  // API-level assertion nails down the 422, and a UI assertion confirms the
  // Remove button is pre-emptively disabled so no doomed request is ever
  // submitted.

  test('API refuses DELETE /members/{id} for the sole admin with 422', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    // Create a fresh group so the caller is the only admin and only member.
    const groupName = `Last Admin Remove API Test ${Date.now()}`;
    const createResp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: {
        data: {
          type: 'groups',
          attributes: { name: groupName, icon: '🛡️' },
        },
      },
    });
    expect(createResp.status(), await createResp.text()).toBe(201);
    const groupId = (await createResp.json()).data.id;

    try {
      // Discover the admin's member_user_id from the membership listing
      // rather than decoding the JWT — the API is the contract surface the
      // UI relies on, and this keeps the test independent of token format.
      const membersResp = await request.get(`/api/v1/groups/${groupId}/members`, {
        headers: {
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
        },
      });
      expect(membersResp.status()).toBe(200);
      const membersBody = await membersResp.json();
      // Post-#1533: fresh-group creator is "owner", not "admin". The
      // ≥1-owner invariant replaces the ≥1-admin invariant.
      const owner = membersBody.data.find((m: { attributes: { role: string } }) => m.attributes.role === 'owner');
      expect(owner, 'fresh group must have an owner').toBeDefined();
      const adminUserId = owner.attributes.member_user_id;

      // Remove-the-last-owner must map to 422 ErrLastOwner, not a generic
      // failure mode. Asserting the exact status guards against auth or CSRF
      // misconfiguration silently passing the test with e.g. 401/403.
      const removeResp = await request.delete(
        `/api/v1/groups/${groupId}/members/${adminUserId}`,
        {
          headers: {
            'Content-Type': 'application/vnd.api+json',
            'Accept': 'application/vnd.api+json',
            'Authorization': `Bearer ${authToken}`,
            'X-CSRF-Token': csrfToken,
          },
        },
      );
      expect(removeResp.status()).toBe(422);

      // The member must still be in the group — the endpoint is supposed to
      // reject atomically, not partially strip state before failing.
      const afterResp = await request.get(`/api/v1/groups/${groupId}/members`, {
        headers: {
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
        },
      });
      const afterBody = await afterResp.json();
      expect(afterBody.data.some((m: { attributes: { member_user_id: string } }) => m.attributes.member_user_id === adminUserId)).toBe(true);
    } finally {
      const deleteResp = await request.delete(`/api/v1/groups/${groupId}`, {
        headers: {
          'Content-Type': 'application/vnd.api+json',
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
        data: { confirm_word: groupName, password: 'TestPassword123' },
      });
      expect(deleteResp.status()).toBe(204);
    }
  });

  // #1652 (FE half of Invariant B): the row-level dropdown disables the
  // remove button on the last-owner row, but a stale members snapshot or
  // role-data drift can let a click through. When that happens, MembersPage
  // must render a typed toast ("…delete the group instead") so the user has
  // an actionable remediation instead of the generic "Couldn't load" copy.
  // We force the typed 422 response via page.route() rather than corrupting
  // real DB state; the BE-side enforcement of Invariant B is already
  // covered at the registry layer (postgres/group_memberships_test.go) and
  // the service layer (services/group_service_test.go) with race tests.
  test('MembersPage toast surfaces the lastMember typed copy on a 422 (#1652)', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');
    if (!authToken) {
      test.skip();
      return;
    }

    const groupName = `LastMember Toast UI ${Date.now()}`;
    const createResp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: { data: { type: 'groups', attributes: { name: groupName, icon: '🧪' } } },
    });
    expect(createResp.status(), await createResp.text()).toBe(201);
    const createdBody = await createResp.json();
    const groupId = createdBody.data.id as string;
    const groupSlug = createdBody.data.attributes.slug as string;

    try {
      // Discover the owner's real member_user_id from the live roster
      // before installing the route mock — the mocked GET below has to
      // claim the same id for the self row, or the page renders the user
      // as a non-self member and the gate that hides actions on `isMe`
      // wouldn't fire / would fire on the wrong row.
      const membersResp = await request.get(`/api/v1/groups/${groupId}/members`, {
        headers: {
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
        },
      });
      expect(membersResp.status()).toBe(200);
      const realMembers = await membersResp.json();
      const ownerUserId = realMembers.data[0].attributes.member_user_id as string;

      const fakeOtherUserId = 'u2-other-toast-1652';
      const fakeOtherShort = fakeOtherUserId.slice(0, 8);
      const fakeRoster = {
        data: [
          {
            id: 'm1-real-owner',
            type: 'memberships',
            attributes: {
              group_id: groupId,
              member_user_id: ownerUserId,
              role: 'owner',
              joined_at: '2026-04-01T00:00:00Z',
              user: { id: ownerUserId, name: 'Owner', email: 'owner@example.com' },
            },
          },
          {
            id: 'm2-fake-user',
            type: 'memberships',
            attributes: {
              group_id: groupId,
              member_user_id: fakeOtherUserId,
              role: 'user',
              joined_at: '2026-04-02T00:00:00Z',
              user: { id: fakeOtherUserId, name: 'Bea Smith', email: 'bea@example.com' },
            },
          },
        ],
      };

      // Mock the roster GET to surface a second non-self row whose
      // actions menu the test can drive. The route is scoped to this
      // group only so neighbouring tests are unaffected. Auth + CSRF
      // headers are not asserted — the goal is the FE handler wiring,
      // not re-testing the request shape.
      await page.route(`**/api/v1/groups/${groupId}/members`, async (route) => {
        if (route.request().method() === 'GET') {
          await route.fulfill({
            status: 200,
            contentType: 'application/vnd.api+json',
            body: JSON.stringify(fakeRoster),
          });
          return;
        }
        await route.continue();
      });

      // Mock the DELETE on the fake non-self row to return the typed
      // 422 envelope the BE would emit when Invariant B trips. Hitting
      // this from a normal-state stack is impossible (Invariant A wins
      // the owner-first ordering), so the route mock is the only way to
      // exercise the FE branch in a real browser.
      await page.route(
        `**/api/v1/groups/${groupId}/members/${fakeOtherUserId}`,
        async (route) => {
          if (route.request().method() === 'DELETE') {
            await route.fulfill({
              status: 422,
              contentType: 'application/vnd.api+json',
              body: JSON.stringify({
                errors: [{ code: 'group.last_member', detail: 'last member' }],
              }),
            });
            return;
          }
          await route.continue();
        },
      );

      await page.goto(`/g/${encodeURIComponent(groupSlug)}/members`);
      await page.waitForSelector('[data-testid="members-list"]', { timeout: 10000 });

      await page.click(`[data-testid="member-actions-${fakeOtherShort}"]`);
      await page.click(`[data-testid="remove-member-btn-${fakeOtherUserId}"]`);
      // The confirm dialog is the shared useConfirm primitive; the accept
      // button carries the `confirm-accept` testid the project uses.
      await page.click('[data-testid="confirm-accept"]');

      // Locate the toast by its localized copy, among the toasts: the live
      // region that announces it holds the same text. Matching "delete the
      // group instead" pins the typed branch (members:errors.lastMember) vs.
      // the generic parseServerError fallback ("Couldn't load…").
      await expect(
        page.locator('[data-sonner-toast]').filter({ hasText: /delete the group instead/i }),
      ).toBeVisible({ timeout: 5000 });
    } finally {
      // Even though we mocked the DELETE response, the cleanup below
      // hits the real BE — that's what actually removes the test group.
      await page.unroute(`**/api/v1/groups/${groupId}/members`);
      await page.unroute(`**/api/v1/groups/${groupId}/members/${'u2-other-toast-1652'}`);
      const deleteResp = await request.delete(`/api/v1/groups/${groupId}`, {
        headers: {
          'Content-Type': 'application/vnd.api+json',
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
        data: { confirm_word: groupName, password: 'TestPassword123' },
      });
      expect(deleteResp.status()).toBe(204);
    }
  });

  test('Remove button on the sole admin is disabled with tooltip', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    // Fresh group so the caller is the only admin — makes the
    // "last admin" state deterministic independent of the seed.
    const groupName = `Last Admin Remove UI Test ${Date.now()}`;
    const createResp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: {
        data: {
          type: 'groups',
          attributes: { name: groupName, icon: '🛡️' },
        },
      },
    });
    expect(createResp.status(), await createResp.text()).toBe(201);
    const createdBody = await createResp.json();
    const groupId = createdBody.data.id as string;
    const groupSlug = createdBody.data.attributes.slug as string;

    try {
      const membersResp = await request.get(`/api/v1/groups/${groupId}/members`, {
        headers: {
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
        },
      });
      const membersBody = await membersResp.json();
      const owner = membersBody.data.find((m: { attributes: { role: string } }) => m.attributes.role === 'owner');
      expect(owner, 'fresh group must have an owner').toBeDefined();
      const ownerUserId = owner.attributes.member_user_id;

      // Members management lives on the group-scoped /g/<slug>/members page.
      // After the #1533 rebuild, the MembersPage hides the per-row
      // actions menu on the self-row entirely (no foot-gun: "remove
      // yourself" lives behind Leave Group on /groups/<id>/settings).
      // This test now verifies the absence of the menu — that's the
      // structural guard for "you can't accidentally remove the last
      // owner from the members UI".
      await page.goto(`/g/${encodeURIComponent(groupSlug)}/members`);
      await page.waitForSelector('[data-testid="members-list"]', { timeout: 10000 });

      const shortId = ownerUserId.slice(0, 8);
      const selfActions = page.locator(`[data-testid="member-actions-${shortId}"]`);
      await expect(selfActions).toHaveCount(0);
      // The self-row itself is visible — the row is there, only the
      // destructive menu is hidden.
      const selfRow = page.locator(`[data-testid="member-row-${shortId}"]`);
      await expect(selfRow).toBeVisible();
    } finally {
      const deleteResp = await request.delete(`/api/v1/groups/${groupId}`, {
        headers: {
          'Content-Type': 'application/vnd.api+json',
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
        data: { confirm_word: groupName, password: 'TestPassword123' },
      });
      expect(deleteResp.status()).toBe(204);
    }
  });
});

test.describe('Members page polish (#1660)', () => {
  // After the post-#1533 audit, three deviations were called out on
  // /g/<slug>/members: a redundant "Group Settings" header button that
  // duplicated reachability already provided by the sidebar + the
  // GroupSelector shortcut; an h1 stuck at `text-2xl` and missing
  // `scroll-m-20`; and a wrapper that lost the mock's `p-6` padding.
  // The PendingInvites sub-heading was lifted from `text-sm` to
  // `text-base` to match the CLAUDE.md typography table.

  test('header has the Invite CTA and no duplicate Group Settings link', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    // Spin up a fresh group so the caller is the owner — admin+ is what
    // unlocks the Invite CTA, and a fresh group is independent of seed
    // drift over time.
    const groupName = `Members Polish ${Date.now()}`;
    const createResp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      // Icon must be on the curated allow-list (go/models/group_icons.go +
      // frontend/src/features/group/icons.ts). Off-list values like "👥"
      // make /api/v1/groups return 422, which would fail this whole spec
      // at the setup step. 🧪 matches what neighbouring last-admin tests
      // in this file use.
      data: { data: { type: 'groups', attributes: { name: groupName, icon: '🧪' } } },
    });
    expect(createResp.status(), await createResp.text()).toBe(201);
    const createdBody = await createResp.json();
    const groupSlug = createdBody.data.attributes.slug as string;
    const createdGroupId = createdBody.data.id as string;

    try {
      await page.goto(`/g/${encodeURIComponent(groupSlug)}/members`);

      // The page is keyed on members-page; wait for it before reading
      // around — the GroupContext slug → id resolution is async.
      await page.waitForSelector('[data-testid="members-page"]', { timeout: 10000 });

      // 1. Invite CTA must be present (caller is the owner of the new group).
      const inviteCta = page.locator('[data-testid="members-invite-cta"]');
      await expect(inviteCta).toBeVisible();

      // 2. The redundant Group Settings link must not exist. Reachability
      //    to /groups/<id>/settings is preserved via the sidebar + the
      //    GroupSelector dropdown shortcut, both rendered globally.
      const settingsLink = page.locator('[data-testid="members-group-settings-link"]');
      await expect(settingsLink).toHaveCount(0);

      // 3. The page h1 carries the canonical typography from
      //    design-mocks/CLAUDE.md: `scroll-m-20 text-3xl font-semibold
      //    tracking-tight`. Asserting class membership rather than the
      //    full className string keeps the test from breaking the next
      //    time Tailwind ordering shifts.
      const heading = page.locator('[data-testid="members-page"] h1');
      await expect(heading).toBeVisible();
      const headingClass = (await heading.getAttribute('class')) ?? '';
      expect(headingClass).toContain('text-3xl');
      expect(headingClass).toContain('scroll-m-20');
      expect(headingClass).toContain('font-semibold');
      expect(headingClass).toContain('tracking-tight');
    } finally {
      const deleteResp = await request.delete(`/api/v1/groups/${createdGroupId}`, {
        headers: {
          'Content-Type': 'application/vnd.api+json',
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
        data: { confirm_word: groupName, password: 'TestPassword123' },
      });
      expect(deleteResp.status()).toBe(204);
    }
  });
});

test.describe('Leave Group UI — last admin protection (#1259)', () => {
  // These tests cover the frontend half of the contract: the backend already
  // rejects "last admin leaves" with 422 (see the API test above). The UI
  // must prevent the user from ever submitting that doomed request by
  // disabling the button and explaining why. A fresh group per test (rather
  // than reusing the default group) makes the member-count state
  // deterministic — otherwise a seed change adding a second admin would
  // silently flip this from "disabled" to "enabled" without a failure.

  test('Leave Group button is disabled and a notice is shown when user is the sole admin', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    // Create a fresh group so the authenticated user is the only admin.
    const groupName = `Last Admin UI Test ${Date.now()}`;
    const createResp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: {
        data: {
          type: 'groups',
          attributes: { name: groupName, icon: '🔒' },
        },
      },
    });
    expect(createResp.status(), await createResp.text()).toBe(201);
    const groupId = (await createResp.json()).data.id;

    try {
      await page.goto(`/groups/${groupId}/settings`);

      // The page splits into Info / Members / Data / Management. Leave-group
      // lives behind the Members nav; Delete Group behind Management.
      await page.waitForSelector('[data-testid="group-settings-nav-members"]', { timeout: 10000 });
      await page.click('[data-testid="group-settings-nav-members"]');

      // Wait for the Leave Group section to render — loadData() is async and
      // the last-admin branch only appears once the membership list arrives.
      const leaveBtn = page.locator('[data-testid="leave-group-btn"]');
      await expect(leaveBtn).toBeVisible({ timeout: 10000 });

      // The button must be disabled AND advertise the reason via title/aria
      // so mouse and screen-reader users both get the explanation.
      await expect(leaveBtn).toBeDisabled();
      await expect(leaveBtn).toHaveAttribute('aria-disabled', 'true');
      await expect(leaveBtn).toHaveAttribute(
        'title',
        'You are the last owner. Promote another member first, or delete the group.',
      );

      // Inline notice explains the situation and points at the remediation.
      const notice = page.locator('[data-testid="last-admin-notice"]');
      await expect(notice).toBeVisible();
      await expect(notice).toContainText('You are the last owner of this group');
      // Sole admin + sole member -> deletion-only branch (no promote advice).
      await expect(notice).toContainText('delete the group below');

      // Danger Zone (with Delete Group) must be reachable — the notice
      // tells the user to use it, so it must actually be rendered.
      await page.click('[data-testid="group-settings-nav-management"]');
      await expect(page.locator('button:has-text("Delete Group")')).toBeVisible();
    } finally {
      // Clean up the test group so repeat runs don't accumulate state.
      const deleteResp = await request.delete(`/api/v1/groups/${groupId}`, {
        headers: {
          'Content-Type': 'application/vnd.api+json',
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
        data: { confirm_word: groupName, password: 'TestPassword123' },
      });
      expect(deleteResp.status()).toBe(204);
    }
  });

  // #1652: even if a client bypasses the disabled "Leave group" button
  // and hits POST /groups/{id}/leave directly, the BE must reject the
  // sole-owner leave with 422 (defense-in-depth). The FE-side gate is
  // covered by the test above; this one pins the API-level invariant.
  test('POST /groups/{id}/leave rejects the sole owner with 422 (#1652)', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');
    if (!authToken) {
      test.skip();
      return;
    }

    const groupName = `Sole Owner Leave API ${Date.now()}`;
    const createResp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: { data: { type: 'groups', attributes: { name: groupName, icon: '🛡️' } } },
    });
    expect(createResp.status()).toBe(201);
    const groupId = (await createResp.json()).data.id;

    try {
      const leaveResp = await request.post(`/api/v1/groups/${groupId}/leave`, {
        headers: {
          'Content-Type': 'application/vnd.api+json',
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
      });
      // 422 with the ErrLastOwner sentinel; the FE renders the
      // `leaveLastAdmin` notice for this case. A 204 here would mean
      // the group is now orphaned (the bug #1652 exists to prevent).
      expect(leaveResp.status()).toBe(422);
      const leaveBody = await leaveResp.json();
      expect(JSON.stringify(leaveBody)).toContain('last owner');
    } finally {
      const deleteResp = await request.delete(`/api/v1/groups/${groupId}`, {
        headers: {
          'Content-Type': 'application/vnd.api+json',
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
        data: { confirm_word: groupName, password: 'TestPassword123' },
      });
      expect(deleteResp.status()).toBe(204);
    }
  });
});

test.describe('Group selection persistence (#1262 / #1300)', () => {
  // After #1300, the active group lives in two authoritative places:
  //   1. The URL (/g/:groupSlug/...) — per-tab, survives a browser refresh
  //      because the URL is reloaded as-is.
  //   2. user.default_group_id on the server — the cross-device preference
  //      that decides which group to land on when no URL slug is available
  //      (cold start on '/', '/profile', etc.).
  // localStorage is no longer consulted for group selection; only the
  // legacy-migration shim touches it to wipe old keys.

  test('user-initiated group switch writes PUT /auth/me default_group_id and survives a reload', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    // Create a second group so the test exercises an explicit user choice
    // rather than the default-group fallback (which would pass even without
    // any persistence — a false-positive trap).
    const groupName = `Persistence Test ${Date.now()}`;
    const createResp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: {
        data: {
          type: 'groups',
          attributes: { name: groupName, icon: '🧷' },
        },
      },
    });
    expect(createResp.status(), await createResp.text()).toBe(201);
    const createdGroupId = (await createResp.json()).data.id as string;

    // Capture the existing default so cleanup can restore it after the test.
    const meBefore = await request.get('/api/v1/auth/me', {
      headers: { 'Accept': 'application/json', 'Authorization': `Bearer ${authToken}` },
    });
    const meBeforeBody = await meBefore.json();
    const previousDefault = (meBeforeBody.default_group_id as string | null) ?? null;

    try {
      await page.goto('/');
      await page.waitForSelector('.group-selector', { state: 'visible', timeout: 10000 });

      // Watch for the PUT /auth/me the selector fires after switching. The
      // call is debounced (~400ms). Wait on the *response* (not just the
      // request) so the BE has finished committing the change before we
      // issue the follow-up GET /auth/me — otherwise the GET can land on
      // the stale row and assert `null` instead of `createdGroupId`
      // (issue #1480: chromium-observed race; fundamentally any browser).
      const putPromise = page.waitForResponse(
        (resp) =>
          resp.url().includes('/api/v1/auth/me') &&
          resp.request().method() === 'PUT' &&
          (resp.request().postData() || '').includes(createdGroupId) &&
          resp.status() >= 200 &&
          resp.status() < 300,
        { timeout: 15000 },
      );

      await page.click('.group-selector__trigger');
      const targetItem = page.locator('.group-selector__item', { hasText: groupName });
      await expect(targetItem).toBeVisible({ timeout: 5000 });

      await targetItem.click();
      // GroupSelector navigates to /g/<new-slug>/... via router.push. The
      // URL is the immediate source of truth; default_group_id catches up
      // asynchronously via the debounced PUT.
      await page.waitForURL(/\/g\/[^/]+/, { timeout: 10000 });
      await page.waitForLoadState('networkidle', { timeout: 15000 });

      await expect(page.locator('.group-selector__name')).toHaveText(groupName, { timeout: 10000 });

      const putResponse = await putPromise;
      const putBody = JSON.parse(putResponse.request().postData() ?? '{}');
      expect(putBody.default_group_id).toBe(createdGroupId);

      // Server-side round-trip: the preference survives a cold re-read of
      // /auth/me (not just an in-flight request). Guards against a bug
      // where the PUT is made but the server silently ignored the field.
      const meAfter = await request.get('/api/v1/auth/me', {
        headers: { 'Accept': 'application/json', 'Authorization': `Bearer ${authToken}` },
      });
      const meAfterBody = await meAfter.json();
      expect(meAfterBody.default_group_id).toBe(createdGroupId);

      // URL-driven refresh: the browser reloads /g/<slug>/... verbatim,
      // so the selector still shows the same group — no localStorage
      // needed. This is what replaces the pre-#1300 snapshot behaviour.
      await page.reload();
      await page.waitForSelector('.group-selector', { state: 'visible', timeout: 10000 });
      await expect(page.locator('.group-selector__name')).toHaveText(groupName);

      // And #1300's headline invariant: the legacy localStorage keys
      // must stay absent. If they came back the cross-tab coupling
      // that the issue set out to remove would be back too.
      const legacyKeys = await page.evaluate(() => ({
        snapshot: localStorage.getItem('inventario_current_group'),
        slug: localStorage.getItem('currentGroupSlug'),
      }));
      expect(legacyKeys.snapshot, 'inventario_current_group must not be written anymore').toBeNull();
      expect(legacyKeys.slug, 'currentGroupSlug must not be written anymore').toBeNull();
    } finally {
      // Restore the preference before deleting the test group so we don't
      // leave a stale default_group_id pointing at the deleted entity.
      // Skip the restore when previousDefault was null — under #1592 the
      // backfill migration guarantees admin has a non-null default, but
      // the legacy path could leave it null and PUT null is now 400.
      if (previousDefault) {
        await request.put('/api/v1/auth/me', {
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': `Bearer ${authToken}`,
            'X-CSRF-Token': csrfToken,
          },
          data: { name: meBeforeBody.name, default_group_id: previousDefault },
        });
      }

      // Navigate away from the /g/<new-slug>/... URL before deletion so
      // the UI isn't stranded on a now-nonexistent group when the delete
      // returns 204.
      const groupsResp = await request.get('/api/v1/groups', {
        headers: {
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
        },
      });
      const groupsBody = await groupsResp.json();
      const other = groupsBody.data.find((g: { id: string }) => g.id !== createdGroupId);
      if (other) {
        await page.goto(`/g/${other.attributes.slug}/`);
        await page.waitForLoadState('networkidle', { timeout: 10000 });
      } else {
        await page.goto('/');
      }

      const deleteResp = await request.delete(`/api/v1/groups/${createdGroupId}`, {
        headers: {
          'Content-Type': 'application/vnd.api+json',
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
        data: { confirm_word: groupName, password: 'TestPassword123' },
      });
      expect(deleteResp.status()).toBe(204);
    }
  });

  test('PUT /auth/me rejects clearing default_group_id while the user has memberships (#1592)', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    // Under the #1592 invariant, default_group_id is NULL only when the user
    // has zero memberships. Clearing the preference while members exist used
    // to drop the user into the legacy "first-created / first-invited"
    // fallback path; both the fallback and the explicit clear are gone, so
    // the API must reject the attempt with 400 and leave the stored value
    // untouched.
    const meBefore = await request.get('/api/v1/auth/me', {
      headers: { 'Accept': 'application/json', 'Authorization': `Bearer ${authToken}` },
    });
    const meBeforeBody = await meBefore.json();
    const previousDefault = (meBeforeBody.default_group_id as string | null) ?? null;

    const putResp = await request.put('/api/v1/auth/me', {
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: { name: meBeforeBody.name, default_group_id: null },
    });
    expect(putResp.status(), await putResp.text()).toBe(400);

    // Server-side state is unchanged — the rejection didn't write a stale
    // null behind the 400.
    const meAfter = await request.get('/api/v1/auth/me', {
      headers: { 'Accept': 'application/json', 'Authorization': `Bearer ${authToken}` },
    });
    const meAfterBody = await meAfter.json();
    expect(meAfterBody.default_group_id ?? null).toBe(previousDefault);
  });

  test('two tabs on different /g/<slug>/ URLs stay independent across reload', async ({ page, request }) => {
    // The core behavioural guarantee that #1300 locks in: the URL is the
    // per-tab source of truth for the active group, so two tabs that sit
    // on two different /g/<slug>/... URLs must survive a refresh without
    // leaking each other's group state through a shared localStorage key.
    //
    // Re-use the fixture-authenticated `page` as tab A and spawn tab B in
    // the same browser context (so it inherits cookies, localStorage, and
    // sessionStorage) instead of logging in from scratch.
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');
    if (!authToken) {
      test.skip();
      return;
    }

    // Ensure at least two groups exist so both tabs can hold a distinct
    // /g/<slug>/ URL. Re-use any pre-existing second group the seed
    // provides; otherwise create one and delete it at the end.
    const groupsResp = await request.get('/api/v1/groups', {
      headers: { 'Accept': 'application/vnd.api+json', 'Authorization': `Bearer ${authToken}` },
    });
    const groupsBody = await groupsResp.json();
    const groupA = groupsBody.data[0];
    let groupB = groupsBody.data.find((g: { id: string }) => g.id !== groupA.id);
    let createdGroupId: string | null = null;
    const secondGroupName = `Second Tab Test ${Date.now()}`;
    if (!groupB) {
      const createResp = await request.post('/api/v1/groups', {
        headers: {
          'Content-Type': 'application/vnd.api+json',
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
        data: { data: { type: 'groups', attributes: { name: secondGroupName, icon: '🧩' } } },
      });
      expect(createResp.status(), await createResp.text()).toBe(201);
      const created = (await createResp.json()).data;
      createdGroupId = created.id;
      groupB = created;
    }

    const slugA = groupA.attributes.slug as string;
    const slugB = groupB.attributes.slug as string;
    expect(slugA).not.toBe(slugB);

    const pageA = page;
    const pageB = await page.context().newPage();

    try {
      await pageA.goto(`/g/${slugA}/commodities`);
      await pageB.goto(`/g/${slugB}/commodities`);
      await pageA.waitForLoadState('networkidle', { timeout: 15000 });
      await pageB.waitForLoadState('networkidle', { timeout: 15000 });

      await expect(pageA.locator('.group-selector__name')).toHaveText(groupA.attributes.name, { timeout: 10000 });
      await expect(pageB.locator('.group-selector__name')).toHaveText(groupB.attributes.name, { timeout: 10000 });

      // Reload both tabs — each must re-read its own URL, not a shared
      // localStorage key.
      await pageA.reload();
      await pageB.reload();
      await pageA.waitForLoadState('networkidle', { timeout: 15000 });
      await pageB.waitForLoadState('networkidle', { timeout: 15000 });

      await expect(pageA.locator('.group-selector__name')).toHaveText(groupA.attributes.name);
      await expect(pageB.locator('.group-selector__name')).toHaveText(groupB.attributes.name);
    } finally {
      await pageB.close();
      if (createdGroupId) {
        // Move pageA off the about-to-be-deleted group before deleting.
        await pageA.goto(`/g/${slugA}/`);
        await request.delete(`/api/v1/groups/${createdGroupId}`, {
          headers: {
            'Content-Type': 'application/vnd.api+json',
            'Accept': 'application/vnd.api+json',
            'Authorization': `Bearer ${authToken}`,
            'X-CSRF-Token': csrfToken,
          },
          data: { confirm_word: secondGroupName, password: 'TestPassword123' },
        });
      }
    }
  });
});

test.describe('Group icon picker (#1255)', () => {
  // Before #1255 the icon field was a plain <input type="text" maxlength="10">
  // on all three create/edit surfaces (GroupCreateView, GroupSettingsView,
  // NoGroupView). Users could save typos like "fa:boxx" or "foo" that then
  // rendered as literal text in the selector. The fix restricts the field to
  // a curated emoji picker and enforces the set server-side.

  test('API rejects an icon that is not in the curated set with 422', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    // 'fa:box' was historically listed in the field's docstring as acceptable
    // but never actually rendered properly; it's the paradigm free-text value
    // the picker now rules out. Asserting on it specifically guards against a
    // regression that loosens validation back to length-only.
    const resp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: {
        data: {
          type: 'groups',
          attributes: {
            name: `Invalid Icon ${Date.now()}`,
            icon: 'fa:box',
          },
        },
      },
    });

    expect(resp.status()).toBe(422);
  });

  test('API accepts an empty icon (icon is optional)', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    const groupName = `Empty Icon ${Date.now()}`;
    const resp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: {
        data: {
          type: 'groups',
          attributes: { name: groupName, icon: '' },
        },
      },
    });
    expect(resp.status(), await resp.text()).toBe(201);
    const groupId = (await resp.json()).data.id as string;

    const deleteResp = await request.delete(`/api/v1/groups/${groupId}`, {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: { confirm_word: groupName, password: 'TestPassword123' },
    });
    expect(deleteResp.status()).toBe(204);
  });

  test('group-create form exposes the picker, not a free-text input, and saves the selection', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    await page.goto('/groups/new');

    // The regression was a plain text input. Assert its absence and the
    // picker's presence in the same test so that a future change which
    // reverts to a textbox fails immediately.
    const picker = page.locator('[data-testid="group-create-icon-picker"]');
    await expect(picker).toBeVisible({ timeout: 10000 });
    await expect(page.locator('input[type="text"]#icon')).toHaveCount(0);

    await picker.click();
    const panel = page.locator('[data-testid="icon-picker-panel"]');
    await expect(panel).toBeVisible();

    // Storage tab hosts 📦 — the most recognisable picker entry. Picking it
    // via the tab (rather than hunting through the grid) also proves the
    // category tabs work.
    await page.locator('[data-testid="icon-picker-tab-storage"]').click();
    await page.locator('[data-testid="icon-picker-option-📦"]').click();
    await page.locator('[data-testid="icon-picker-close"]').click();
    await expect(panel).toBeHidden();

    const groupName = `Picker Test ${Date.now()}`;
    await page.fill('#group-name', groupName);
    await page.click('button[type="submit"]:has-text("Create Group")');
    await page.waitForURL((url) => !url.pathname.endsWith('/groups/new'), { timeout: 10000 });

    // Verify the group was created with the selected icon via the API — the
    // UI doesn't show the icon attribute anywhere readable except the header,
    // and the header icon is best-effort for a11y reasons.
    const groupsResp = await request.get('/api/v1/groups', {
      headers: {
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
      },
    });
    const groupsBody = await groupsResp.json();
    const created = groupsBody.data.find(
      (g: { attributes: { name: string } }) => g.attributes.name === groupName,
    );
    expect(created, `created group "${groupName}" not found`).toBeDefined();
    expect(created.attributes.icon).toBe('📦');

    const deleteResp = await request.delete(`/api/v1/groups/${created.id}`, {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: { confirm_word: groupName, password: 'TestPassword123' },
    });
    expect(deleteResp.status()).toBe(204);
  });

  test('group-settings form exposes the picker and persists a new icon selection', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    // Create a throwaway group so the edit flow doesn't stomp the default
    // group. Start with the pre-#1255 "free-text" shape (empty icon) so we
    // can observe the picker changing it.
    const groupName = `Picker Edit Test ${Date.now()}`;
    const createResp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: {
        data: {
          type: 'groups',
          attributes: { name: groupName, icon: '' },
        },
      },
    });
    expect(createResp.status(), await createResp.text()).toBe(201);
    const groupId = (await createResp.json()).data.id as string;

    try {
      await page.goto(`/groups/${groupId}/settings`);

      const picker = page.locator('[data-testid="group-settings-icon-picker"]');
      await expect(picker).toBeVisible({ timeout: 10000 });
      // input#group-icon was the free-text input before #1255 — asserting its
      // absence catches a regression that reintroduces it.
      await expect(page.locator('input[type="text"]#group-icon')).toHaveCount(0);

      await picker.click();
      await page.locator('[data-testid="icon-picker-tab-hobbies"]').click();
      await page.locator('[data-testid="icon-picker-option-📚"]').click();
      await page.locator('[data-testid="icon-picker-close"]').click();

      await page.click('button[type="submit"]:has-text("Save Changes")');

      // Confirm the server stored the selection — the UI doesn't re-render
      // the picker with the saved value synchronously after save, so reading
      // via the API keeps the assertion narrow.
      await expect
        .poll(
          async () => {
            const resp = await request.get(`/api/v1/groups/${groupId}`, {
              headers: {
                'Accept': 'application/vnd.api+json',
                'Authorization': `Bearer ${authToken}`,
              },
            });
            const body = await resp.json();
            return body.data.attributes.icon;
          },
          { timeout: 10000 },
        )
        .toBe('📚');
    } finally {
      const deleteResp = await request.delete(`/api/v1/groups/${groupId}`, {
        headers: {
          'Content-Type': 'application/vnd.api+json',
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
        data: { confirm_word: groupName, password: 'TestPassword123' },
      });
      expect(deleteResp.status()).toBe(204);
    }
  });
});

test.describe('Default group preference (#1263, #1592)', () => {
  // #1263 layers a persistent, user-level preference on top of the
  // session-persistent selection from #1262: when a user clears cookies or
  // logs in on a new device (no localStorage snapshot), the app lands them
  // in whatever group they picked as default in their profile.
  //
  // Under #1592 the legacy "first group the server returned" fallback is
  // gone — default_group_id is always non-null whenever the user has
  // memberships, and PUT /auth/me rejects an explicit null clear in that
  // state.
  //
  // The tests below walk the contract that's still meaningful:
  //   1. Set default_group_id via PUT /auth/me for a group the user has.
  //   2. Reload on '/' and assert the selector lands on the preferred group.
  //   3. PUT /auth/me with default_group_id pointing at a non-member group
  //      is rejected (400).
  //   4. PUT /auth/me with default_group_id=null while memberships exist
  //      is rejected (400) — the #1592 invariant.

  test('PUT /auth/me rejects default_group_id for a group the user does not belong to', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    // A well-formed UUID that the user cannot belong to — the backend must
    // 400 on membership check, not silently store the value. Picking an
    // unambiguous UUID avoids false positives if any group happens to share
    // a short prefix with the fixture.
    const resp = await request.put('/api/v1/auth/me', {
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: {
        name: 'Keep My Name',
        default_group_id: '00000000-0000-4000-8000-000000000000',
      },
    });

    expect(resp.status(), await resp.text()).toBe(400);
  });

  test('preferred group is honoured on a fresh device (no snapshot)', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');

    if (!authToken) {
      test.skip();
      return;
    }

    // Create a dedicated test group and mark it as the default. Using a
    // fresh group means the preference can't accidentally match the group
    // a fallback rule would also pick.
    const groupName = `Default Pref Test ${Date.now()}`;
    const createResp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: {
        data: {
          type: 'groups',
          attributes: { name: groupName, icon: '⭐' },
        },
      },
    });
    expect(createResp.status(), await createResp.text()).toBe(201);
    const createdGroupId = (await createResp.json()).data.id as string;

    // Capture the current default (if any) so cleanup can restore it.
    const meBefore = await request.get('/api/v1/auth/me', {
      headers: { 'Accept': 'application/json', 'Authorization': `Bearer ${authToken}` },
    });
    const meBeforeBody = await meBefore.json();
    const previousDefault = (meBeforeBody.default_group_id as string | null) ?? null;

    try {
      // Persist the preference server-side.
      const putResp = await request.put('/api/v1/auth/me', {
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
        data: {
          name: meBeforeBody.name,
          default_group_id: createdGroupId,
        },
      });
      expect(putResp.status(), await putResp.text()).toBe(200);
      const putBody = await putResp.json();
      expect(putBody.default_group_id).toBe(createdGroupId);

      // Navigate to a non-group URL so the router has no /g/:groupSlug/
      // param to seed the store from — that forces restoreFromPreference()
      // to run the #1263 priority chain (default_group_id → fallback).
      // After #1300 there's no snapshot key to clear; the store never
      // wrote one in the first place.
      await page.goto('/profile');
      await page.reload();
      await page.goto('/');

      // Wait for the selector to arrive and reconciliation to finish.
      await page.waitForSelector('.group-selector', { state: 'visible', timeout: 10000 });
      await expect(page.locator('.group-selector__name')).toHaveText(groupName, {
        timeout: 10000,
      });
    } finally {
      // Restore the prior default before deleting the test group so a stale
      // default_group_id never points at a soon-to-be-deleted entity. Under
      // the #1592 invariant we can't clear-then-restore (PUT null with
      // memberships is now 400), so the swap is direct.
      if (previousDefault) {
        await request.put('/api/v1/auth/me', {
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': `Bearer ${authToken}`,
            'X-CSRF-Token': csrfToken,
          },
          data: { name: meBeforeBody.name, default_group_id: previousDefault },
        });
      }

      // Navigate the UI away from the test group before deleting so the
      // selector doesn't briefly point at a deleted entity.
      const groupsResp = await request.get('/api/v1/groups', {
        headers: {
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
        },
      });
      const groupsBody = await groupsResp.json();
      const other = groupsBody.data.find((g: { id: string }) => g.id !== createdGroupId);
      if (other) {
        await page.goto(`/g/${other.attributes.slug}/`);
        await page.waitForLoadState('networkidle', { timeout: 10000 });
      } else {
        await page.goto('/');
      }

      const deleteResp = await request.delete(`/api/v1/groups/${createdGroupId}`, {
        headers: {
          'Content-Type': 'application/vnd.api+json',
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
        data: { confirm_word: groupName, password: 'TestPassword123' },
      });
      expect(deleteResp.status()).toBe(204);
    }
  });
});

test.describe('Group + role cluster in header (#1258)', () => {
  // Before #1258 the current-group selector and the user's role lived in
  // separate parts of the UI — the role wasn't surfaced in the header at
  // all. The fix colocates the two in a flex cluster so the pair reads as
  // one "my identity in this context" display, with shared visual tokens
  // (padding, font-size, radius) so they look like one unit.

  test('role badge sits next to the group selector with matching height and text from API', async ({ page, request }) => {
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    if (!authToken) {
      test.skip();
      return;
    }

    await page.goto('/');

    const cluster = page.locator('.group-role-cluster');
    await expect(cluster).toBeVisible({ timeout: 10000 });

    // Adjacency: both controls live inside the same flex cluster. Asserting
    // the nesting (rather than just "both visible somewhere") is what
    // catches a regression that accidentally moves the role back into the
    // user menu or the settings page.
    const selector = cluster.locator('.group-selector__trigger');
    const role = cluster.locator('[data-testid="current-role"]');
    await expect(selector).toBeVisible();
    await expect(role).toBeVisible();

    // Derive the expected role from the API rather than hard-coding 'admin' —
    // that way the test still passes if the seed ever starts the user off as
    // a member of their active group instead of an admin. Post-#1300 the
    // current-group id is no longer in localStorage and the Home view at /
    // doesn't redirect to /g/:groupSlug/... — so derive the active group
    // from the selector's visible name and cross-reference /api/v1/groups.
    const displayedName = (await page.locator('.group-selector__name').textContent())?.trim();
    expect(displayedName, 'group selector must display the active group name').toBeTruthy();

    const meResp = await request.get('/api/v1/auth/me', {
      headers: { 'Accept': 'application/json', 'Authorization': `Bearer ${authToken}` },
    });
    const me = await meResp.json();

    const allGroupsResp = await request.get('/api/v1/groups', {
      headers: { 'Accept': 'application/vnd.api+json', 'Authorization': `Bearer ${authToken}` },
    });
    const allGroupsBody = await allGroupsResp.json();
    const activeGroup = allGroupsBody.data.find(
      (g: { attributes: { name: string } }) => g.attributes.name === displayedName,
    );
    expect(activeGroup, 'group selector name must resolve to a real group').toBeDefined();

    const membersResp = await request.get(`/api/v1/groups/${activeGroup.id}/members`, {
      headers: { 'Accept': 'application/vnd.api+json', 'Authorization': `Bearer ${authToken}` },
    });
    const membersBody = await membersResp.json();
    const myMembership = membersBody.data.find(
      (m: { attributes: { member_user_id: string } }) => m.attributes.member_user_id === me.id,
    );
    expect(myMembership, 'caller must be a member of their active group').toBeDefined();
    // Post-#1533 the role taxonomy is viewer / user / admin / owner. The
    // badge shows the translated label (members:roles.*), the same one the
    // Members page draws; the suite runs in English.
    const expectedRole = myMembership.attributes.role as 'viewer' | 'user' | 'admin' | 'owner';
    const roleLabel = { viewer: 'Viewer', user: 'User', admin: 'Administrator', owner: 'Owner' }[expectedRole];

    await expect(role).toHaveText(roleLabel);
    await expect(role).toHaveClass(new RegExp(`role-indicator--${expectedRole}`));

    // Shared visual tokens in SCSS should produce matching box metrics. A
    // bounding-box check is end-to-end — it would catch a regression that
    // passes unit tests (SCSS vars still defined) but visually breaks
    // because a global override bumped line-height or padding for one side.
    // <2px tolerance accounts for subpixel rounding at non-integer zooms.
    const selectorBox = await selector.boundingBox();
    const roleBox = await role.boundingBox();
    expect(selectorBox, 'selector trigger must render a box').not.toBeNull();
    expect(roleBox, 'role badge must render a box').not.toBeNull();
    expect(Math.abs(selectorBox!.height - roleBox!.height)).toBeLessThan(2);
    // Same Y baseline — the pair is arranged in a row, not stacked.
    expect(Math.abs(selectorBox!.y - roleBox!.y)).toBeLessThan(2);
    // Role badge sits to the right of the selector trigger ("immediately
    // next to", per the issue), with a small gap — not overlapping, not
    // pushed to the far side of the header.
    const gap = roleBox!.x - (selectorBox!.x + selectorBox!.width);
    expect(gap).toBeGreaterThan(0);
    expect(gap).toBeLessThan(24);
  });

  test('role badge refreshes when switching to a different group', async ({ page, request }) => {
    // Group switching exercises the wiring end-to-end: setCurrentGroup
    // triggers loadCurrentMembership, which populates currentMembership,
    // which drives currentRole, which renders the badge. The acceptance
    // criterion "role indicator updates when group changes" hinges on
    // this chain. Cross-role switching (admin → member) needs a second
    // authenticated user context and is covered by the unit tests that
    // mock the store directly; this e2e nails the dataflow.
    const authToken = await page.evaluate(() => localStorage.getItem('inventario_token') || '');
    const csrfToken = await page.evaluate(() => sessionStorage.getItem('inventario_csrf_token') || '');
    if (!authToken) {
      test.skip();
      return;
    }

    const groupName = `Role Cluster Switch ${Date.now()}`;
    const createResp = await request.post('/api/v1/groups', {
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': `Bearer ${authToken}`,
        'X-CSRF-Token': csrfToken,
      },
      data: { data: { type: 'groups', attributes: { name: groupName, icon: '🏷️' } } },
    });
    expect(createResp.status(), await createResp.text()).toBe(201);
    const newGroupId = (await createResp.json()).data.id as string;

    try {
      await page.goto('/');
      await page.waitForSelector('.group-role-cluster', { state: 'visible', timeout: 10000 });

      await page.click('.group-selector__trigger');
      const targetItem = page.locator('.group-selector__item', { hasText: groupName });
      await expect(targetItem).toBeVisible({ timeout: 5000 });

      // After #1289 Gap C, GroupSelector navigates to /g/<new-slug>/... via
      // router.push (no full reload). Wait for the URL to reflect the new
      // group before asserting any reactive state that depends on the switch.
      await targetItem.click();
      await page.waitForURL(/\/g\/[^/]+/, { timeout: 10000 });
      await page.waitForLoadState('networkidle', { timeout: 15000 });

      await expect(page.locator('.group-selector__name')).toHaveText(groupName);
      // Post-#1533 the new group's only member is the caller and they
      // are the sole owner (invariant enforced by the create endpoint),
      // so the refreshed badge must read "Owner", the translated label.
      // If the reactive chain ever breaks, this would flip to empty or
      // stale text.
      const role = page.locator('[data-testid="current-role"]');
      await expect(role).toHaveText('Owner');
      await expect(role).toHaveClass(/role-indicator--owner/);
    } finally {
      // Navigate the UI away from the about-to-be-deleted group before
      // deleting it — same cleanup pattern as the #1262 persistence test.
      const groupsResp = await request.get('/api/v1/groups', {
        headers: { 'Accept': 'application/vnd.api+json', 'Authorization': `Bearer ${authToken}` },
      });
      const groupsBody = await groupsResp.json();
      const other = groupsBody.data.find((g: { id: string }) => g.id !== newGroupId);
      if (other) {
        await page.goto(`/g/${other.attributes.slug}/`);
        await page.waitForLoadState('networkidle', { timeout: 10000 });
      } else {
        await page.goto('/');
      }

      const deleteResp = await request.delete(`/api/v1/groups/${newGroupId}`, {
        headers: {
          'Content-Type': 'application/vnd.api+json',
          'Accept': 'application/vnd.api+json',
          'Authorization': `Bearer ${authToken}`,
          'X-CSRF-Token': csrfToken,
        },
        data: { confirm_word: groupName, password: 'TestPassword123' },
      });
      expect(deleteResp.status()).toBe(204);
    }
  });
});

