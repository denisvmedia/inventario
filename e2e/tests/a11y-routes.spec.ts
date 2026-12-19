/**
 * Accessibility sweep over every route of the React router (#3098).
 *
 * Each covered route opens with the seeded data of the e2e stack and gets an
 * axe scan in the light theme and again in the dark one. `axeAudit` runs
 * axe's default rules, which include every WCAG 2.1 A and AA rule, and fails
 * on serious and critical findings. The theme follows `prefers-color-scheme`,
 * so switching it is an emulated media change on the same page, without a
 * reload. One test covers both themes of a route, and the data is seeded once
 * per worker.
 *
 * `ROUTES` lists the covered routes and `SKIPPED` the ones left out, each with
 * its reason. The first test parses `frontend/src/app/router.tsx` and fails
 * when the router has a route that neither list names, or when a list names a
 * route the router no longer has, so a new page cannot ship without a scan or
 * a recorded reason.
 *
 * Browsers: the spec runs on Chromium and WebKit, and skips Firefox. axe reads
 * colors from the styles the engine computes, so contrast is the rule that
 * can differ by engine. Each engine resolves the OKLCH tokens itself, and
 * WebKit is what Safari users get, so the sweep keeps both rather than
 * trusting one engine's numbers.
 * Firefox is left out because `axeAudit` skips the scan there
 * (microsoft/playwright#43967): the run would open every page and check
 * nothing. With one worker, as CI runs it, the spec takes about 3.6 minutes
 * on Chromium and 4.7 minutes on WebKit.
 */
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

import {
  expect,
  test as base,
  type APIRequestContext,
  type Browser,
  type BrowserContext,
  type Locator,
  type Page,
} from '@playwright/test';

import { BASE_URL } from '../setup/urls.js';
import { axeAudit, type AxeAuditOptions } from '../utils/axe.js';
import { TEST_CREDENTIALS } from './includes/auth.js';
import { BACKOFFICE_OPERATOR_CREDENTIALS, loginAsOperator } from './includes/backoffice.js';

const ROUTER_SOURCE = fileURLToPath(new URL('../../frontend/src/app/router.tsx', import.meta.url));

// --- Sessions -------------------------------------------------------------

/** Who opens the page: nobody, the seeded tenant admin, or a back-office operator. */
type Plane = 'public' | 'tenant' | 'backoffice';

type StorageState = Awaited<ReturnType<BrowserContext['storageState']>>;

interface Session {
  storageState: StorageState;
  /** The CSRF tokens live in sessionStorage, which a storage state leaves out. */
  sessionStorage: Record<string, string>;
}

/** Signs in once per worker and plane, through the real login forms. */
class Sessions {
  private readonly cache = new Map<Plane, Promise<Session>>();

  constructor(private readonly browser: Browser) {}

  get(plane: Exclude<Plane, 'public'>): Promise<Session> {
    let session = this.cache.get(plane);
    if (!session) {
      session = this.signIn(plane);
      this.cache.set(plane, session);
    }
    return session;
  }

  private async signIn(plane: Exclude<Plane, 'public'>): Promise<Session> {
    const context = await this.browser.newContext({ baseURL: BASE_URL });
    try {
      const page = await context.newPage();
      if (plane === 'tenant') {
        await page.goto('/login');
        await page.getByTestId('email').fill(TEST_CREDENTIALS.email);
        await page.getByTestId('password').fill(TEST_CREDENTIALS.password);
        await page.getByTestId('login-button').click();
        await expect(page).toHaveURL(/\/g\/[^/]+/, { timeout: 15_000 });
      } else {
        await loginAsOperator(page, BACKOFFICE_OPERATOR_CREDENTIALS);
      }
      const sessionStorage = await page.evaluate(() =>
        Object.fromEntries(Object.entries(window.sessionStorage)),
      );
      return { storageState: await context.storageState(), sessionStorage };
    } finally {
      await context.close();
    }
  }
}

function localStorageValue(session: Session, key: string): string {
  const origin = session.storageState.origins.find((o) => o.origin === new URL(BASE_URL).origin);
  const value = origin?.localStorage.find((e) => e.name === key)?.value;
  if (!value) throw new Error(`no ${key} in the signed-in storage state`);
  return value;
}

// --- Seeded data ------------------------------------------------------------

/** Ids of the seeded data the routes open, plus what the spec creates itself. */
interface World {
  slug: string;
  groupId: string;
  userId: string;
  locationId: string;
  areaId: string;
  /** An item with a photo. */
  commodityId: string;
  /** That photo. */
  imageFileId: string;
  exportId: string;
  intakeId: string;
  inviteToken: string;
  /** A saved view of the tenant admin; its row menu has a destructive item. */
  savedViewName: string;
}

interface OperatorWorld {
  tenantId: string;
}

interface Ids extends World {
  operator?: OperatorWorld;
}

async function json<T>(api: APIRequestContext, url: string): Promise<T> {
  const resp = await api.get(url);
  expect(resp.ok(), `GET ${url} → ${resp.status()}`).toBe(true);
  return (await resp.json()) as T;
}

interface FileRow {
  id: string;
  type: string;
  links?: Array<{ entity_type: string; entity_id: string }>;
}

/** Deletes something the setup created. */
type Undo = () => Promise<unknown>;

/**
 * Finds the ids in the seeded default group of the tenant admin, and creates
 * the three things the seed does not have: a batch intake session (scanned by
 * the mock AI provider), a pending invite and a saved view. Each thing it
 * creates adds its deletion to `undo` at once, so a setup that fails halfway
 * still leaves nothing behind.
 */
async function discoverWorld(api: APIRequestContext, undo: Undo[]): Promise<World> {
  const me = await json<{ id: string; default_group_id: string }>(api, '/api/v1/auth/me');
  const groups = await json<{ data: Array<{ id: string; attributes: { slug: string } }> }>(
    api,
    '/api/v1/groups',
  );
  const group = groups.data.find((g) => g.id === me.default_group_id) ?? groups.data[0];
  expect(group, 'the tenant admin has a group').toBeTruthy();
  const slug = group.attributes.slug;
  const base = `/api/v1/g/${encodeURIComponent(slug)}`;

  // A location and an item that carry photos, so the detail pages render
  // their galleries.
  const images = await json<{ data: FileRow[] }>(api, `${base}/files?type=image`);
  const linked = (entity: string) =>
    images.data.find((f) => f.links?.some((l) => l.entity_type === entity));
  const itemPhoto = linked('commodity');
  const locationPhoto = linked('location');
  expect(itemPhoto, 'the seed has an item with a photo').toBeTruthy();
  const commodityId = itemPhoto!.links!.find((l) => l.entity_type === 'commodity')!.entity_id;

  const locations = await json<{ data: Array<{ id: string }> }>(api, `${base}/locations`);
  const locationId =
    locationPhoto?.links?.find((l) => l.entity_type === 'location')?.entity_id ?? locations.data[0]?.id;
  expect(locationId, 'the seed has a location').toBeTruthy();
  const areas = await json<{ data: Array<{ id: string; attributes: { location_id: string } }> }>(
    api,
    `${base}/areas`,
  );
  const areaId = (areas.data.find((a) => a.attributes.location_id === locationId) ?? areas.data[0])?.id;
  expect(areaId, 'the seed has an area').toBeTruthy();

  const exportsList = await json<{ data: Array<{ id: string }> }>(api, `${base}/exports`);
  expect(exportsList.data.length, 'the seed has an export').toBeGreaterThan(0);

  // Batch intake: upload a receipt and let the mock provider scan it. The
  // server caps concurrent uploads per user, and every worker uploads as the
  // same user when it starts, so a 429 is retried until a slot is free.
  const receipt = fs.readFileSync(fileURLToPath(new URL('../fixtures/files/invoice.pdf', import.meta.url)));
  let uploadedFileId = '';
  await expect(async () => {
    const upload = await api.post(`${base}/uploads/file`, {
      multipart: {
        file: { name: `a11y-receipt-${Date.now()}.pdf`, mimeType: 'application/pdf', buffer: receipt },
      },
    });
    expect(upload.status(), `upload → ${await upload.text()}`).toBe(201);
    uploadedFileId = ((await upload.json()) as { id: string }).id;
  }).toPass({ timeout: 30_000 });
  undo.push(() => api.delete(`${base}/files/${uploadedFileId}`));
  const session = await api.post(`${base}/intake/sessions`, {
    headers: { 'Content-Type': 'application/vnd.api+json' },
    data: {
      data: {
        type: 'intake_sessions',
        attributes: {
          client_key: `a11y-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`,
          sources: [{ file_ids: [uploadedFileId], one_item: false }],
        },
      },
    },
  });
  expect(session.status(), `intake session → ${await session.text()}`).toBe(201);
  const intakeId = ((await session.json()) as { data: { id: string } }).data.id;
  undo.push(() => api.delete(`${base}/intake/sessions/${intakeId}`));
  await expect
    .poll(
      async () =>
        (
          await json<{ data: { attributes: { candidates: unknown[] } } }>(
            api,
            `${base}/intake/sessions/${intakeId}`,
          )
        ).data.attributes.candidates.length,
      { message: 'the mock provider scans the receipt', timeout: 30_000 },
    )
    .toBeGreaterThan(0);

  const invite = await api.post(`/api/v1/groups/${group.id}/invites`, {
    headers: { 'Content-Type': 'application/vnd.api+json' },
  });
  expect(invite.status(), `invite → ${await invite.text()}`).toBe(201);
  const inviteBody = (await invite.json()) as { data: { id: string; attributes: { token: string } } };
  undo.push(() => api.delete(`/api/v1/groups/${group.id}/invites/${inviteBody.data.id}`));

  // Each worker makes its own view, so the name tells the rows apart. The
  // query is the dashboard's "Lent out" suggestion: an owned view with any
  // other query would hide the suggestions card from the dashboard scan.
  const savedViewName = `a11y view ${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
  const view = await api.post(`${base}/saved-views`, {
    headers: { 'Content-Type': 'application/vnd.api+json' },
    data: {
      data: {
        type: 'saved_views',
        attributes: { name: savedViewName, query: 'include_inactive=false&sort=name&lent_out=true' },
      },
    },
  });
  expect(view.status(), `saved view → ${await view.text()}`).toBe(201);
  const viewId = ((await view.json()) as { data: { id: string } }).data.id;
  undo.push(() => api.delete(`${base}/saved-views/${viewId}`));

  return {
    slug,
    groupId: group.id,
    userId: me.id,
    locationId,
    areaId,
    commodityId,
    imageFileId: itemPhoto!.id,
    exportId: exportsList.data[0].id,
    intakeId,
    inviteToken: inviteBody.data.attributes.token,
    savedViewName,
  };
}

// --- Fixtures ---------------------------------------------------------------

interface TestFixtures {
  plane: Plane;
  ids: Ids;
}

interface WorkerFixtures {
  sessions: Sessions;
  world: World;
  /** Loads on first use, so a worker without back-office tests never signs in there. */
  operatorWorld: () => Promise<OperatorWorld>;
}

const test = base.extend<TestFixtures, WorkerFixtures>({
  plane: ['tenant', { option: true }],

  storageState: async ({ plane, sessions }, use) => {
    await use(plane === 'public' ? { cookies: [], origins: [] } : (await sessions.get(plane)).storageState);
  },

  page: async ({ page, plane, sessions }, use) => {
    if (plane !== 'public') {
      const { sessionStorage } = await sessions.get(plane);
      // Restore the CSRF tokens unless the app has already rotated them.
      await page.addInitScript((entries: Record<string, string>) => {
        try {
          for (const [key, value] of Object.entries(entries)) {
            if (window.sessionStorage.getItem(key) === null) window.sessionStorage.setItem(key, value);
          }
        } catch {
          // about:blank has no storage.
        }
      }, sessionStorage);
    }
    await use(page);
  },

  ids: async ({ plane, world, operatorWorld }, use) => {
    await use(plane === 'backoffice' ? { ...world, operator: await operatorWorld() } : world);
  },

  sessions: [
    async ({ browser }, use) => {
      await use(new Sessions(browser));
    },
    { scope: 'worker' },
  ],

  world: [
    async ({ sessions, playwright }, use) => {
      const tenant = await sessions.get('tenant');
      const api = await playwright.request.newContext({
        baseURL: BASE_URL,
        extraHTTPHeaders: {
          Accept: 'application/vnd.api+json',
          Authorization: `Bearer ${localStorageValue(tenant, 'inventario_token')}`,
          'X-CSRF-Token': tenant.sessionStorage.inventario_csrf_token ?? '',
        },
      });
      const undo: Undo[] = [];
      try {
        await use(await discoverWorld(api, undo));
      } finally {
        // Newest first: the session refers to the uploaded file.
        for (const step of undo.reverse()) await step().catch(() => {});
        await api.dispose();
      }
    },
    { scope: 'worker' },
  ],

  operatorWorld: [
    async ({ sessions, playwright }, use) => {
      let loaded: Promise<OperatorWorld> | undefined;
      const load = async (): Promise<OperatorWorld> => {
        const operator = await sessions.get('backoffice');
        const api = await playwright.request.newContext({
          baseURL: BASE_URL,
          extraHTTPHeaders: {
            Authorization: `Bearer ${localStorageValue(operator, 'backoffice_access_token')}`,
          },
        });
        try {
          // Admin rows are flat: { id, slug, name, ... }.
          const tenants = await json<{ data: Array<{ id: string; slug: string }> }>(
            api,
            '/api/v1/admin/tenants',
          );
          const tenant = tenants.data.find((t) => t.slug === 'test-org');
          expect(tenant, 'the back office lists the test tenant').toBeTruthy();
          return { tenantId: tenant!.id };
        } finally {
          await api.dispose();
        }
      };
      await use(() => (loaded ??= load()));
    },
    { scope: 'worker' },
  ],
});

// --- Routes -----------------------------------------------------------------

interface RouteCase {
  /** The route pattern as the router resolves it, nesting included. */
  route: string;
  /** Tells several cases of one route apart. */
  variant?: string;
  plane: Plane;
  url: (ids: Ids) => string;
  /** Visible once the page shows its data. */
  ready: (page: Page) => Locator;
  /** Steps after the page is ready, such as opening an overlay. */
  then?: (page: Page, ids: Ids) => Promise<void>;
  /**
   * Scopes the scan to these selectors. An open menu marks the rest of the
   * page aria-hidden, so a case that opens one scans inside the menu. axe
   * fails when the selectors match nothing, so a selector can also hold the
   * state under test.
   */
  include?: string[];
  /**
   * Axe rules turned off on this route, each with the open issues that keep
   * it off. A rule is never turned off without an issue, and never for every
   * route. When an issue closes, remove it here; when a rule has no issue
   * left on a route, remove the rule.
   */
  disabledRules?: Record<string, number[]>;
}

const testId = (id: string) => (page: Page) => page.getByTestId(id);
const heading = (page: Page) => page.getByRole('heading', { level: 1 });
const dialog = (page: Page) => page.getByRole('dialog');
const inGroup = (path: string) => (ids: Ids) => `/g/${encodeURIComponent(ids.slug)}${path}`;

const PLACEHOLDER_TOKEN = 'a11y-placeholder-token';

const SETTINGS_SECTIONS = ['account', 'appearance', 'notifications', 'privacy', 'help'];
const GROUP_SETTINGS_SECTIONS = ['info', 'sections', 'members', 'notifications', 'data', 'management'];

const ROUTES: RouteCase[] = [
  // Public pages.
  { route: '/', variant: 'signed out', plane: 'public', url: () => '/', ready: testId('landing-page') },
  { route: '/login', plane: 'public', url: () => '/login', ready: testId('login-page') },
  { route: '/register', plane: 'public', url: () => '/register', ready: testId('register-page') },
  { route: '/forgot-password', plane: 'public', url: () => '/forgot-password', ready: testId('forgot-page') },
  // The token is checked on submit, so a placeholder shows the form.
  {
    route: '/reset-password',
    plane: 'public',
    url: () => `/reset-password?token=${PLACEHOLDER_TOKEN}`,
    ready: testId('reset-page'),
  },
  // A real link needs the emailed token; a placeholder shows the invalid-link state.
  {
    route: '/verify-email',
    variant: 'invalid link',
    plane: 'public',
    url: () => `/verify-email?token=${PLACEHOLDER_TOKEN}`,
    ready: (page) => page.locator('.status-message:not(.verifying)'),
  },
  {
    route: '/resend-verification',
    plane: 'public',
    url: () => '/resend-verification',
    ready: testId('resend-verification-page'),
  },
  {
    route: '/magic-link',
    variant: 'invalid link',
    plane: 'public',
    url: () => `/magic-link?token=${PLACEHOLDER_TOKEN}`,
    ready: testId('magic-link-error'),
  },
  {
    route: '/invite/:token',
    plane: 'public',
    url: (ids) => `/invite/${encodeURIComponent(ids.inviteToken)}`,
    ready: testId('invite-page'),
  },
  { route: '/privacy', plane: 'public', url: () => '/privacy', ready: heading },
  { route: '/terms', plane: 'public', url: () => '/terms', ready: heading },
  { route: '/maintenance', plane: 'public', url: () => '/maintenance', ready: testId('page-maintenance') },
  { route: '*', plane: 'public', url: () => '/a11y-no-such-page', ready: testId('page-not-found') },
  {
    route: '/backoffice/login',
    plane: 'public',
    url: () => '/backoffice/login',
    ready: testId('backoffice-login-page'),
  },

  // Signed in, outside a group.
  { route: '/no-group', plane: 'tenant', url: () => '/no-group', ready: testId('no-group-view') },
  { route: '/profile', plane: 'tenant', url: () => '/profile', ready: testId('profile-page') },
  { route: '/profile/edit', plane: 'tenant', url: () => '/profile/edit', ready: testId('profile-photo-section') },
  { route: '/profile/sessions', plane: 'tenant', url: () => '/profile/sessions', ready: testId('sessions-list') },
  { route: '/profile/api-tokens', plane: 'tenant', url: () => '/profile/api-tokens', ready: testId('api-tokens-page') },
  {
    route: '/profile/login-history',
    plane: 'tenant',
    url: () => '/profile/login-history',
    ready: testId('login-history-list'),
  },
  ...SETTINGS_SECTIONS.map(
    (section): RouteCase => ({
      route: '/settings',
      variant: section,
      plane: 'tenant',
      url: () => `/settings?section=${section}`,
      ready: testId(`section-${section}`),
    }),
  ),
  { route: '/groups/new', plane: 'tenant', url: () => '/groups/new', ready: testId('create-group-page') },
  ...GROUP_SETTINGS_SECTIONS.map(
    (section): RouteCase => ({
      route: '/groups/:groupId/settings',
      variant: section,
      plane: 'tenant',
      url: (ids) => `/groups/${encodeURIComponent(ids.groupId)}/settings?section=${section}`,
      ready: testId(`group-section-${section}`),
    }),
  ),
  { route: '/whats-new', plane: 'tenant', url: () => '/whats-new', ready: testId('whats-new-page') },

  // Inside the seeded group.
  { route: '/g/:groupSlug', plane: 'tenant', url: inGroup(''), ready: testId('page-commodities') },
  { route: '/g/:groupSlug/locations', plane: 'tenant', url: inGroup('/locations'), ready: testId('page-locations') },
  { route: '/g/:groupSlug/locations/new', plane: 'tenant', url: inGroup('/locations/new'), ready: dialog },
  {
    route: '/g/:groupSlug/locations/:id',
    plane: 'tenant',
    url: (ids) => inGroup(`/locations/${ids.locationId}`)(ids),
    ready: testId('page-location-detail'),
  },
  {
    route: '/g/:groupSlug/locations/:id/edit',
    plane: 'tenant',
    url: (ids) => inGroup(`/locations/${ids.locationId}/edit`)(ids),
    ready: dialog,
  },
  {
    route: '/g/:groupSlug/areas/:id',
    plane: 'tenant',
    url: (ids) => inGroup(`/areas/${ids.areaId}`)(ids),
    ready: testId('page-area-detail'),
  },
  {
    route: '/g/:groupSlug/areas/:id/edit',
    plane: 'tenant',
    url: (ids) => inGroup(`/areas/${ids.areaId}/edit`)(ids),
    ready: dialog,
  },
  {
    route: '/g/:groupSlug/commodities',
    plane: 'tenant',
    url: inGroup('/commodities'),
    ready: (page) => page.getByTestId('commodity-card').first(),
  },
  // The dialog opens over the item list, whose tag chips are scanned too.
  { route: '/g/:groupSlug/commodities/new', plane: 'tenant', url: inGroup('/commodities/new'), ready: dialog },
  {
    route: '/g/:groupSlug/commodities/:id',
    plane: 'tenant',
    url: (ids) => inGroup(`/commodities/${ids.commodityId}`)(ids),
    ready: testId('page-commodity-detail'),
  },
  // The same route opened from the list mounts the detail as a sheet.
  {
    route: '/g/:groupSlug/commodities/:id',
    variant: 'sheet over the list',
    plane: 'tenant',
    url: inGroup('/commodities'),
    ready: (page) => page.getByTestId('commodity-card-link').first(),
    then: async (page) => {
      await page.getByTestId('commodity-card-link').first().click();
      await expect(page.getByTestId('sheet-commodity-detail')).toBeVisible();
    },
  },
  {
    route: '/g/:groupSlug/commodities/:id/edit',
    plane: 'tenant',
    url: (ids) => inGroup(`/commodities/${ids.commodityId}/edit`)(ids),
    // A direct visit renders the edit form as a page; over the list it is
    // the same form in the item sheet.
    ready: testId('commodity-edit-form'),
  },
  {
    route: '/g/:groupSlug/commodities/:id/print',
    plane: 'tenant',
    url: (ids) => inGroup(`/commodities/${ids.commodityId}/print`)(ids),
    ready: testId('page-commodity-print'),
  },
  {
    route: '/g/:groupSlug/intake/:id',
    plane: 'tenant',
    url: (ids) => inGroup(`/intake/${ids.intakeId}`)(ids),
    ready: testId('page-intake'),
  },
  {
    route: '/g/:groupSlug/labels',
    plane: 'tenant',
    url: (ids) => inGroup(`/labels?item=${ids.commodityId}`)(ids),
    ready: testId('page-labels'),
  },
  { route: '/g/:groupSlug/files', plane: 'tenant', url: inGroup('/files'), ready: testId('page-files') },
  // The viewer opens over the file list, which is scanned too.
  {
    route: '/g/:groupSlug/files/:id',
    plane: 'tenant',
    url: (ids) => inGroup(`/files/${ids.imageFileId}`)(ids),
    ready: dialog,
  },
  {
    route: '/g/:groupSlug/files/:id/edit',
    plane: 'tenant',
    url: (ids) => inGroup(`/files/${ids.imageFileId}/edit`)(ids),
    ready: testId('page-file-edit'),
  },
  { route: '/g/:groupSlug/tags', plane: 'tenant', url: inGroup('/tags'), ready: testId('page-tags') },
  { route: '/g/:groupSlug/views', plane: 'tenant', url: inGroup('/views'), ready: testId('page-saved-views') },
  // A focused destructive menu item draws red text on a red tint (#3132).
  // The menu opens from the keyboard, so the pointer cannot move the focus.
  // Radix marks the focused item data-highlighted; the scan covers only that
  // item, so both themes fail if the focus has moved.
  {
    route: '/g/:groupSlug/views',
    variant: 'focused destructive menu item',
    plane: 'tenant',
    url: inGroup('/views'),
    ready: testId('page-saved-views'),
    then: async (page, ids) => {
      const row = page.getByTestId('saved-view-row').filter({ hasText: ids.savedViewName });
      await row.getByTestId('saved-view-actions').focus();
      await page.keyboard.press('Enter');
      const item = page.getByRole('menu').getByTestId('saved-view-delete');
      await item.focus();
      await expect(item).toBeFocused();
    },
    include: ['[role="menu"][data-state="open"] [data-highlighted][data-variant="destructive"]'],
  },
  { route: '/g/:groupSlug/sellers', plane: 'tenant', url: inGroup('/sellers'), ready: testId('page-sellers') },
  {
    route: '/g/:groupSlug/item-types',
    plane: 'tenant',
    url: inGroup('/item-types'),
    ready: testId('page-item-types'),
  },
  {
    route: '/g/:groupSlug/custom-fields',
    plane: 'tenant',
    url: inGroup('/custom-fields'),
    ready: testId('page-custom-fields'),
  },
  { route: '/g/:groupSlug/lent', plane: 'tenant', url: inGroup('/lent'), ready: testId('page-lent') },
  { route: '/g/:groupSlug/trash', plane: 'tenant', url: inGroup('/trash'), ready: testId('page-trash') },
  {
    route: '/g/:groupSlug/in-service',
    plane: 'tenant',
    url: inGroup('/in-service'),
    ready: testId('page-in-service'),
  },
  { route: '/g/:groupSlug/members', plane: 'tenant', url: inGroup('/members'), ready: testId('members-page') },
  { route: '/g/:groupSlug/exports', plane: 'tenant', url: inGroup('/exports'), ready: testId('page-exports') },
  {
    route: '/g/:groupSlug/exports/new',
    plane: 'tenant',
    url: inGroup('/exports/new'),
    ready: testId('page-export-new'),
  },
  {
    route: '/g/:groupSlug/exports/import',
    plane: 'tenant',
    url: inGroup('/exports/import'),
    ready: testId('page-export-import'),
  },
  {
    route: '/g/:groupSlug/exports/:id',
    plane: 'tenant',
    url: (ids) => inGroup(`/exports/${ids.exportId}`)(ids),
    ready: testId('page-export-detail'),
  },
  {
    route: '/g/:groupSlug/exports/:id/restore',
    plane: 'tenant',
    url: (ids) => inGroup(`/exports/${ids.exportId}/restore`)(ids),
    ready: testId('page-export-restore'),
  },
  {
    route: '/g/:groupSlug/search',
    plane: 'tenant',
    url: inGroup('/search?q=photo'),
    ready: testId('search-page'),
  },
  { route: '/g/:groupSlug/warranties', plane: 'tenant', url: inGroup('/warranties'), ready: testId('page-warranties') },
  {
    route: '/g/:groupSlug/maintenance',
    plane: 'tenant',
    url: inGroup('/maintenance'),
    ready: testId('page-maintenance'),
  },
  { route: '/g/:groupSlug/upcoming', plane: 'tenant', url: inGroup('/upcoming'), ready: testId('page-upcoming') },
  { route: '/g/:groupSlug/inbox', plane: 'tenant', url: inGroup('/inbox'), ready: testId('page-inbox') },
  { route: '/g/:groupSlug/reports', plane: 'tenant', url: inGroup('/reports'), ready: testId('page-reports') },
  {
    route: '/g/:groupSlug/reports/analytics',
    plane: 'tenant',
    url: inGroup('/reports/analytics'),
    ready: testId('page-dashboard'),
  },
  {
    route: '/g/:groupSlug/reports/insurance',
    plane: 'tenant',
    url: inGroup('/reports/insurance'),
    ready: testId('page-insurance-report'),
  },

  // The back office.
  { route: '/backoffice/me', plane: 'backoffice', url: () => '/backoffice/me', ready: testId('backoffice-me-card') },
  { route: '/admin/tenants', plane: 'backoffice', url: () => '/admin/tenants', ready: testId('admin-tenants-page') },
  {
    route: '/admin/tenants/:tenantId',
    plane: 'backoffice',
    url: (ids) => `/admin/tenants/${ids.operator!.tenantId}`,
    ready: testId('admin-tenant-detail-page'),
  },
  {
    route: '/admin/users/:userId',
    plane: 'backoffice',
    url: (ids) => `/admin/users/${ids.userId}`,
    ready: testId('admin-user-detail-page'),
  },
  { route: '/admin/groups', plane: 'backoffice', url: () => '/admin/groups', ready: testId('admin-groups-page') },
  {
    route: '/admin/groups/:groupId',
    plane: 'backoffice',
    url: (ids) => `/admin/groups/${ids.groupId}`,
    ready: testId('admin-group-detail-page'),
  },
  {
    route: '/admin/failed-jobs',
    plane: 'backoffice',
    url: () => '/admin/failed-jobs',
    ready: testId('admin-failed-jobs-page'),
  },
];

/** Routes the sweep leaves out, with the reason. */
const SKIPPED: Record<string, string> = {
  '/welcome':
    'replays an item drafted while signed out and redirects to it; without such a draft it only redirects',
  '/plans': 'redirects to the group home unless the deployment turns the plans flag on, and the e2e stack does not',
  '/help': 'redirects to /settings?section=help, which is covered',
  '/_dev/ui-showcase': 'a dev-only design reference, left out of production builds',
  '/locations': 'legacy unscoped path, redirects into the group',
  '/locations/*': 'legacy unscoped path, redirects into the group',
  '/commodities': 'legacy unscoped path, redirects into the group',
  '/commodities/*': 'legacy unscoped path, redirects into the group',
  '/warranties': 'legacy unscoped path, redirects into the group',
  '/warranties/*': 'legacy unscoped path, redirects into the group',
  '/files': 'legacy unscoped path, redirects into the group',
  '/files/*': 'legacy unscoped path, redirects into the group',
  '/exports': 'legacy unscoped path, redirects into the group',
  '/exports/*': 'legacy unscoped path, redirects into the group',
  '/g/:groupSlug/backup': 'redirects to /g/:groupSlug/exports, which is covered',
  '/admin': 'redirects to /admin/tenants, which is covered',
  '/admin/users': 'redirects to /admin/tenants, which is covered',
};

// --- Page state -------------------------------------------------------------

/**
 * Waits for the color transitions a theme switch starts. Buttons and inputs
 * fade their colors (transition-colors), and an axe scan in the middle of the
 * fade reads a color that is neither theme's. Two animation frames make sure
 * the browser has styled the new class and created the transitions (WebKit
 * creates them only then); after that, the running ones are polled out.
 */
async function colorTransitionsDone(page: Page): Promise<void> {
  await page.evaluate(
    () =>
      new Promise<void>((resolve) => {
        requestAnimationFrame(() => requestAnimationFrame(() => resolve()));
      }),
  );
  await expect
    .poll(() =>
      page.evaluate(
        () =>
          document
            .getAnimations()
            .filter((a) => a instanceof CSSTransition && a.playState === 'running').length,
      ),
    )
    .toBe(0);
}

// --- Router parsing -----------------------------------------------------------

function removeBraces(text: string): string {
  let previous: string;
  let current = text;
  do {
    previous = current;
    current = current.replace(/\{[^{}]*\}/g, '');
  } while (current !== previous);
  return current;
}

/**
 * Returns every route pattern router.tsx renders an element for, with nested
 * paths joined to their parents. The JSX is scanned rather than imported: the
 * module pulls in the whole app through lazy imports and path aliases.
 */
function routerPatterns(source: string): Set<string> {
  // Only comments that cannot start inside a string: JSX comments, and block
  // or line comments that open a line. A path such as "/files/*" holds a "/*".
  const code = source
    .replace(/\{\s*\/\*[\s\S]*?\*\/\s*\}/g, '')
    .replace(/^\s*\/\*[\s\S]*?\*\//gm, '')
    .replace(/^\s*\/\/.*$/gm, '');
  const patterns = new Set<string>();
  const open: string[] = [];
  const tag = /<\/Route>|<Route(?=[\s/>])/g;
  for (let m = tag.exec(code); m; m = tag.exec(code)) {
    if (m[0] === '</Route>') {
      expect(open.length, 'a </Route> in router.tsx closes an open <Route>').toBeGreaterThan(0);
      open.pop();
      continue;
    }
    // Find the end of the opening tag, stepping over attribute expressions.
    let depth = 0;
    let end = m.index + m[0].length;
    for (; end < code.length; end++) {
      const ch = code[end];
      if (depth === 0 && ch === '"') {
        end = code.indexOf('"', end + 1);
        if (end < 0) break;
      } else if (ch === '{') depth++;
      else if (ch === '}') depth--;
      else if (depth === 0 && ch === '>') break;
    }
    if (end < 0 || end >= code.length) {
      throw new Error(`router.tsx: cannot find the end of the <Route> tag at offset ${m.index}`);
    }
    const tagText = code
      .slice(m.index, end + 1)
      // path={"/x"}, path={'/x'} and path={`/x`} read as path="/x".
      .replace(/=\{\s*(?:"([^"]*)"|'([^']*)'|`([^`$]*)`)\s*\}/g, (_, a, b, c) => `="${a ?? b ?? c}"`);
    const attributes = removeBraces(tagText);
    const selfClosing = code[end - 1] === '/';
    const path = /\spath="([^"]*)"/.exec(attributes)?.[1];
    // Any other path, such as a variable, cannot be read here; failing keeps
    // such a route from slipping past the check unaudited.
    if (path === undefined && /\spath=/.test(attributes)) {
      throw new Error(
        `router.tsx: cannot read the path of ${tagText.slice(0, 100)}; write the path as a string literal`,
      );
    }
    const parent = open.at(-1) ?? '';
    let resolved = parent;
    if (path !== undefined) {
      resolved = path.startsWith('/') || parent === '' ? path : `${parent.replace(/\/$/, '')}/${path}`;
    }
    const renders = /\selement=/.test(attributes);
    if (renders && (path !== undefined || /\sindex[\s/>]/.test(attributes))) patterns.add(resolved);
    if (!selfClosing) open.push(resolved);
    tag.lastIndex = end + 1;
  }
  expect(open, 'every <Route> in router.tsx is closed').toEqual([]);
  return patterns;
}

// --- Tests ------------------------------------------------------------------

test.describe('Accessibility of every route', () => {
  test.skip(
    ({ browserName }) => browserName === 'firefox',
    'axeAudit skips the scan on Firefox (microsoft/playwright#43967)',
  );

  test('every route of the router is audited or skipped with a reason', () => {
    const inRouter = routerPatterns(fs.readFileSync(ROUTER_SOURCE, 'utf8'));
    const covered = new Set(ROUTES.map((r) => r.route));
    const skipped = new Set(Object.keys(SKIPPED));

    const missing = [...inRouter].filter((r) => !covered.has(r) && !skipped.has(r)).sort();
    expect.soft(missing, 'routes in router.tsx that are neither in ROUTES nor in SKIPPED').toEqual([]);
    const stale = [...covered, ...skipped].filter((r) => !inRouter.has(r)).sort();
    expect.soft(stale, 'routes listed here that router.tsx no longer has').toEqual([]);
    const both = [...covered].filter((r) => skipped.has(r)).sort();
    expect.soft(both, 'routes both audited and skipped').toEqual([]);
  });

  for (const plane of ['public', 'tenant', 'backoffice'] as const) {
    test.describe(`${plane} pages`, () => {
      test.use({ plane });

      for (const route of ROUTES.filter((r) => r.plane === plane)) {
        const title = route.variant ? `${route.route} (${route.variant})` : route.route;
        test(title, async ({ page, ids }) => {
          const disabled = route.disabledRules ?? {};
          for (const issue of new Set(Object.values(disabled).flat())) {
            test.info().annotations.push({
              type: 'issue',
              description: `https://github.com/denisvmedia/inventario/issues/${issue}`,
            });
          }
          const axe: AxeAuditOptions = {
            disableRules: Object.keys(disabled),
            include: route.include,
            soft: true,
          };

          await page.emulateMedia({ colorScheme: 'light' });
          await page.goto(route.url(ids));
          await expect(route.ready(page)).toBeVisible({ timeout: 15_000 });
          await route.then?.(page, ids);
          // Loading placeholders stand in for data until it arrives: the
          // Skeleton primitive, and regions that mark themselves busy.
          await expect(
            page.locator('[data-slot="skeleton"]:visible, [aria-busy="true"]:visible'),
          ).toHaveCount(0, { timeout: 15_000 });

          const html = page.locator('html');
          await expect(html).toHaveClass(/(^|\s)light(\s|$)/);
          await axeAudit(page, { ...axe, label: 'light' });

          await page.emulateMedia({ colorScheme: 'dark' });
          await expect(html).toHaveClass(/(^|\s)dark(\s|$)/);
          await colorTransitionsDone(page);
          await axeAudit(page, { ...axe, label: 'dark' });
        });
      }
    });
  }
});
