/**
 * The sidebar and the command palette offer the same pages (#3294), and the
 * sidebar keeps records and follow-up work in sight while setup folds away
 * (#3301).
 *
 * Every sidebar row and palette page carries `data-nav-id`, so the two lists
 * compare by id and by visible label. The palette adds Search, which has no
 * sidebar row. Saved views are item lists, not pages, and are left out.
 *
 * The specs that change a group's sections or saved views work in a
 * throwaway group, so parallel specs never see them.
 */
import { expect, test as plain, type APIRequestContext, type Locator, type Page } from '@playwright/test'

import { test } from '../fixtures/app-fixture.js'
import { login, ORPHAN_TEST_CREDENTIALS } from './includes/auth.js'
import {
  createCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  resolveActiveGroup,
  type ApiAuth,
} from './includes/commodities-api.js'
import { createGroup, deleteGroup, type Group } from './includes/temporary-group.js'

const LAPTOP = { width: 1366, height: 840 }
const PHONE = { width: 390, height: 844 }
const FOLLOW_UP = ['upcoming', 'warranties', 'maintenance', 'lent', 'inService']
const EVERYDAY = ['items', 'locations', 'files', 'inbox', ...FOLLOW_UP]
const OPEN_SECTIONS_KEY = 'inventario-sidebar-open-sections'

function headers(auth: ApiAuth): Record<string, string> {
  return {
    'Content-Type': 'application/vnd.api+json',
    Accept: 'application/vnd.api+json',
    Authorization: `Bearer ${auth.accessToken}`,
    'X-CSRF-Token': auth.csrfToken,
  }
}

async function hideAllSections(request: APIRequestContext, auth: ApiAuth, group: Group) {
  const resp = await request.put(`/api/v1/groups/${group.id}/hidden-sections`, {
    headers: headers(auth),
    data: {
      data: {
        type: 'groups',
        attributes: { hidden_sections: ['warranties', 'maintenance', 'loans', 'upcoming'] },
      },
    },
  })
  expect(resp.status(), await resp.text()).toBe(200)
}

async function pinSavedViews(request: APIRequestContext, auth: ApiAuth, group: Group, count: number) {
  for (let i = 1; i <= count; i++) {
    const resp = await request.post(`/api/v1/g/${encodeURIComponent(group.slug)}/saved-views`, {
      headers: headers(auth),
      data: {
        data: {
          type: 'saved_views',
          attributes: {
            name: `View ${i}`,
            icon: 'archive',
            query: `include_inactive=false&q=view${i}&sort=name`,
            show_in_sidebar: true,
          },
        },
      },
    })
    expect(resp.ok(), `POST /saved-views → ${resp.status()}`).toBe(true)
  }
}

// A group of its own with a few items and five saved views in the sidebar,
// so the list is taller than a laptop window.
async function createEstablishedGroup(request: APIRequestContext, auth: ApiAuth): Promise<Group> {
  const group = await createGroup(request, auth)
  const { areaId } = await ensureLocationAndArea(request, auth, group.slug)
  for (const name of ['Drill', 'Ladder', 'Kettle']) {
    await createCommodityViaAPI(request, auth, group.slug, { name, areaId })
  }
  await pinSavedViews(request, auth, group, 5)
  return group
}

// The sidebar's rows and Help as id → visible label, after unfolding every
// folded section by its toggle. Personal renders before the group loads, so
// the wait is for a row that only the loaded group has (`firstId`).
async function sidebarPages(sidebar: Locator, firstId: string): Promise<Record<string, string>> {
  const nav = sidebar.getByTestId('sidebar-nav')
  await expect(nav.locator(`a[data-nav-id="${firstId}"]`)).toBeVisible()
  for (const toggle of await nav.locator('button[data-testid$="-toggle"]').all()) {
    if ((await toggle.getAttribute('aria-expanded')) === 'true') continue
    await toggle.click()
    await expect(toggle).toHaveAttribute('aria-expanded', 'true')
  }
  return Object.fromEntries(
    await sidebar.locator('a[data-nav-id]').evaluateAll((links) =>
      links.map((a) => [a.getAttribute('data-nav-id')!, a.querySelector('span')!.childNodes[0]!.textContent!.trim()]),
    ),
  )
}

// The palette's pages as id → visible label, opened with the shortcut and
// closed with Escape.
async function palettePages(page: Page, firstId: string): Promise<Record<string, string>> {
  await page.keyboard.press('ControlOrMeta+KeyK')
  const palette = page.getByTestId('command-palette')
  await expect(palette.locator(`[data-nav-id="${firstId}"]`)).toBeVisible()
  const pages = Object.fromEntries(
    await palette.locator('[data-nav-id]').evaluateAll((rows) =>
      rows.map((row) => [row.getAttribute('data-nav-id')!, row.querySelector('span')!.textContent!.trim()]),
    ),
  )
  await page.keyboard.press('Escape')
  await expect(palette).toBeHidden()
  return pages
}

async function expectSameNavigation(page: Page, firstId = 'items') {
  const sidebar = page.locator('[data-slot="sidebar"]').first()
  const fromSidebar = await sidebarPages(sidebar, firstId)
  const fromPalette = await palettePages(page, firstId)
  const { search, ...rest } = fromPalette
  expect(rest).toEqual(fromSidebar)
  return { fromSidebar, search }
}

async function box(locator: Locator) {
  const b = await locator.boundingBox()
  expect(b, 'element has a box').not.toBeNull()
  return b!
}

// The element lies inside the scrolling list, by `margin` px clear of its
// edges, and above the fixed footer. Measured again until it holds, since
// the list scrolls after the rows around it load.
async function expectInSight(sidebar: Locator, target: Locator, name: string, margin = 0) {
  await expect(async () => {
    const nav = await box(sidebar.getByTestId('sidebar-nav'))
    const row = await box(target)
    const footer = await box(sidebar.locator('[data-slot="sidebar-footer"]'))
    expect(row.y, `${name} top`).toBeGreaterThanOrEqual(nav.y + margin - 1)
    expect(row.y + row.height, `${name} bottom`).toBeLessThanOrEqual(nav.y + nav.height - margin + 1)
    expect(row.y + row.height, `${name} above the footer`).toBeLessThanOrEqual(footer.y + 1)
  }).toPass({ timeout: 5_000 })
}

async function expectRowInSight(sidebar: Locator, id: string, margin = 0) {
  await expectInSight(sidebar, sidebar.locator(`a[data-nav-id="${id}"]`), id, margin)
}

// The list's scroll offset once the frames after an action are drawn, so a
// jump the action causes has happened by then.
async function settledScrollTop(nav: Locator): Promise<number> {
  return nav.evaluate(
    (el) =>
      new Promise<number>((resolve) =>
        requestAnimationFrame(() => requestAnimationFrame(() => resolve(el.scrollTop))),
      ),
  )
}

// Scrolls the list with the mouse wheel, as a member would, until it rests.
async function wheelDown(page: Page, nav: Locator) {
  await nav.hover()
  await page.mouse.wheel(0, 2000)
  await expect.poll(() => nav.evaluate((el) => el.scrollTop)).toBeGreaterThan(0)
  let last = -1
  await expect
    .poll(async () => {
      const now = await settledScrollTop(nav)
      const still = now === last
      last = now
      return still
    })
    .toBe(true)
}

// The most animations the element runs at once while `action` takes effect:
// sampled every frame until 300 ms after its data-state changes.
async function animationsDuring(content: Locator, action: () => Promise<void>): Promise<number> {
  const sampled = content.evaluate(
    (el) =>
      new Promise<number>((resolve) => {
        const from = el.getAttribute('data-state')
        const giveUp = performance.now() + 5_000
        let end = Infinity
        let most = 0
        const tick = () => {
          most = Math.max(most, el.getAnimations().length)
          const now = performance.now()
          if (end === Infinity && el.getAttribute('data-state') !== from) end = now + 300
          if (now < end && now < giveUp) requestAnimationFrame(tick)
          else resolve(most)
        }
        requestAnimationFrame(tick)
      }),
  )
  await action()
  return sampled
}

async function expectFixedFooter(page: Page, sidebar: Locator) {
  const footer = await box(sidebar.locator('[data-slot="sidebar-footer"]'))
  const viewport = page.viewportSize()!
  expect(Math.round(footer.y + footer.height)).toBe(viewport.height)
  await expect(sidebar.getByTestId('sidebar-help')).toBeInViewport({ ratio: 1 })
  await expect(sidebar.getByTestId('user-menu')).toBeInViewport({ ratio: 1 })
}

test.describe('Navigation commands match the sidebar (#3294)', () => {
  test.use({ viewport: LAPTOP })

  test('an owner sees every page in both, with the same labels', async ({ page, request }) => {
    const auth = await extractApiAuth(page)
    const group = await resolveActiveGroup(request, auth)
    await page.goto(`/g/${encodeURIComponent(group.slug)}/commodities`)
    const { fromSidebar, search } = await expectSameNavigation(page)
    expect(search).toBe('Search')
    for (const id of ['inbox', 'upcoming', 'maintenance', 'lent', 'inService', 'reports', 'files']) {
      expect(Object.keys(fromSidebar)).toContain(id)
    }
    expect(fromSidebar.groupSettings).toBe('Group settings')
    expect(fromSidebar.preferences).toBe('Preferences')
  })

  test('a group with its sections turned off leaves them out of both', async ({ page, request }) => {
    const auth = await extractApiAuth(page)
    const group = await createGroup(request, auth)
    try {
      await hideAllSections(request, auth, group)
      await page.goto(`/g/${encodeURIComponent(group.slug)}/commodities`)
      const { fromSidebar } = await expectSameNavigation(page)
      for (const id of FOLLOW_UP) expect(Object.keys(fromSidebar)).not.toContain(id)
      expect(Object.keys(fromSidebar)).toContain('inbox')
    } finally {
      await deleteGroup(request, auth, group)
    }
  })

  test.describe('typing a visible label', () => {
    for (const [label, path] of [
      ['Inbox', 'inbox'],
      ['Upcoming', 'upcoming'],
      ['Maintenance', 'maintenance'],
      ['Lent out', 'lent'],
      ['In service', 'in-service'],
      ['Reports', 'reports'],
    ]) {
      test(`offers ${label} first and opens it in the current group`, async ({ page, request }) => {
        const auth = await extractApiAuth(page)
        const group = await resolveActiveGroup(request, auth)
        const root = `/g/${encodeURIComponent(group.slug)}`
        await page.goto(`${root}/locations`)
        await page.getByTestId('header-search').click()
        const palette = page.getByTestId('command-palette')
        await palette.locator('input[role="combobox"]').fill(label)
        const first = palette.locator('[cmdk-item][aria-selected="true"]')
        await expect(first).toHaveAttribute('data-testid', /^palette-page-/)
        await expect(first).toContainText(label)
        // Set apart from the records: under Pages, above the search.
        await expect(palette.locator('[cmdk-group]:not([hidden]) [cmdk-group-heading]').first()).toHaveText('Pages')
        await page.keyboard.press('Enter')
        await expect(palette).toBeHidden()
        await expect(page).toHaveURL(new RegExp(`${root}/${path}$`))
      })
    }

    test('clearing the query brings the selected row back into sight', async ({ page, request }) => {
      const auth = await extractApiAuth(page)
      const group = await resolveActiveGroup(request, auth)
      await page.goto(`/g/${encodeURIComponent(group.slug)}/locations`)
      await page.getByTestId('header-search').click()
      const palette = page.getByTestId('command-palette')
      const input = palette.locator('input[role="combobox"]')
      await input.fill('lent')
      await expect(palette.locator('[cmdk-item][aria-selected="true"]')).toHaveAttribute('data-nav-id', 'lent')
      await input.fill('')
      const selected = palette.locator('[cmdk-item][aria-selected="true"]')
      await expect(selected).toHaveAttribute('data-nav-id', 'items')
      const list = await box(palette.locator('[cmdk-list]'))
      await expect
        .poll(async () => {
          const row = await box(selected)
          return row.y >= list.y - 1 && row.y + row.height <= list.y + list.height + 1
        })
        .toBe(true)
    })

    test('Escape closes the palette and returns focus', async ({ page, request }) => {
      const auth = await extractApiAuth(page)
      const group = await resolveActiveGroup(request, auth)
      await page.goto(`/g/${encodeURIComponent(group.slug)}/locations`)
      await page.getByTestId('header-search').click()
      const palette = page.getByTestId('command-palette')
      await palette.locator('input[role="combobox"]').fill('Lent out')
      await expect(palette.getByTestId('palette-page-lent')).toBeVisible()
      await page.keyboard.press('Escape')
      await expect(palette).toBeHidden()
      await expect(page.getByTestId('header-search')).toBeFocused()
      await expect(page).toHaveURL(/\/locations$/)
    })
  })
})

plain.describe('Navigation commands without a group (#3294)', () => {
  plain.use({ viewport: LAPTOP })

  plain('a user without a group sees the personal pages and Help in both', async ({ page }) => {
    await page.goto('/login')
    await login(page, undefined, ORPHAN_TEST_CREDENTIALS)
    await expect(page).toHaveURL(/\/no-group/)
    const { fromSidebar, search } = await expectSameNavigation(page, 'profile')
    expect(search).toBeUndefined()
    expect(Object.keys(fromSidebar)).toEqual(['profile', 'preferences', 'help'])
  })
})

test.describe('Sidebar layout (#3301)', () => {
  test.describe('at laptop height', () => {
    test.use({ viewport: LAPTOP })

    test('a small household reaches records and follow-up work without scrolling', async ({ page, request }) => {
      const auth = await extractApiAuth(page)
      const group = await createGroup(request, auth)
      try {
        await page.goto(`/g/${encodeURIComponent(group.slug)}/commodities`)
        const sidebar = page.locator('[data-slot="sidebar"]').first()
        await expect(sidebar.locator('a[data-nav-id="inService"]')).toBeVisible()
        for (const id of EVERYDAY) await expectRowInSight(sidebar, id)
        expect(await sidebar.getByTestId('sidebar-nav').evaluate((el) => el.scrollTop)).toBe(0)
        // Setup folds behind labels that are themselves in sight.
        for (const name of ['Catalog', 'Group']) {
          const toggle = sidebar.getByRole('button', { name, exact: true })
          await expect(toggle).toHaveAttribute('aria-expanded', 'false')
          await expect(toggle).toBeInViewport({ ratio: 1 })
        }
        await expectFixedFooter(page, sidebar)
      } finally {
        await deleteGroup(request, auth, group)
      }
    })

    test('an established inventory with saved views shows its overflow', async ({ page, request }) => {
      const auth = await extractApiAuth(page)
      const group = await createEstablishedGroup(request, auth)
      try {
        await page.goto(`/g/${encodeURIComponent(group.slug)}/commodities`)
        const sidebar = page.locator('[data-slot="sidebar"]').first()
        await expect(sidebar.getByTestId('sidebar-saved-view')).toHaveCount(5)
        for (const id of EVERYDAY) await expectRowInSight(sidebar, id)

        const nav = sidebar.getByTestId('sidebar-nav')
        await expect(nav).toHaveAttribute('data-overflow', 'bottom')
        const more = sidebar.getByTestId('sidebar-more')
        await expect(more).toBeVisible()
        await more.click()
        await expect.poll(() => nav.evaluate((el) => el.scrollTop)).toBeGreaterThan(0)
        await expect(nav).toHaveAttribute('data-overflow', /top|both/)
        await nav.evaluate((el) => el.scrollTo({ top: el.scrollHeight }))
        await expect(nav).toHaveAttribute('data-overflow', 'top')
        await expect(more).toBeHidden()
        await expectRowInSight(sidebar, 'preferences')
      } finally {
        await deleteGroup(request, auth, group)
      }
    })

    test('a deep link opens its section and reveals the current row above the footer', async ({ page, request }) => {
      const auth = await extractApiAuth(page)
      const group = await resolveActiveGroup(request, auth)
      const root = `/g/${encodeURIComponent(group.slug)}`
      await page.goto(`${root}/trash`)
      const sidebar = page.locator('[data-slot="sidebar"]').first()
      const trash = sidebar.locator('a[data-nav-id="trash"]')
      await expect(trash).toHaveAttribute('aria-current', 'page')
      await expect(sidebar.getByRole('button', { name: 'Group', exact: true })).toHaveAttribute('aria-expanded', 'true')
      await expectRowInSight(sidebar, 'trash', 24)
      await expectFixedFooter(page, sidebar)

      // With every section open the list is longer than the window; a link
      // into the bottom of it still lands in sight.
      await page.evaluate((key) => localStorage.setItem(key, JSON.stringify({ catalog: true, group: true })), OPEN_SECTIONS_KEY)
      await page.goto(`${root}/inbox`)
      await page.goto(`${root}/exports`)
      await expect(sidebar.locator('a[data-nav-id="backup"]')).toHaveAttribute('aria-current', 'page')
      await expectRowInSight(sidebar, 'backup', 24)
      await expect(sidebar.getByTestId('sidebar-nav')).toHaveAttribute('data-overflow', /top|both/)
    })

    test('folded sections open by keyboard and stay open', async ({ page, request, browserName }) => {
      const auth = await extractApiAuth(page)
      const group = await resolveActiveGroup(request, auth)
      await page.goto(`/g/${encodeURIComponent(group.slug)}/commodities`)
      // Focus set while the page is still loading does not stay put.
      await expect(page.getByTestId('commodities-search')).toBeVisible()
      await expect(page.getByTestId('sidebar-inbox-count')).toBeVisible()
      const sidebar = page.locator('[data-slot="sidebar"]').first()
      const toggle = sidebar.getByRole('button', { name: 'Catalog', exact: true })
      await toggle.press('Enter')
      await expect(toggle).toHaveAttribute('aria-expanded', 'true')
      // WebKit moves to links with Alt+Tab, as Safari does by default.
      await page.keyboard.press(browserName === 'webkit' ? 'Alt+Tab' : 'Tab')
      await expect(sidebar.locator('a[data-nav-id="tags"]')).toBeFocused()
      await expectRowInSight(sidebar, 'tags')
      await page.reload()
      await expect(sidebar.getByRole('button', { name: 'Catalog', exact: true })).toHaveAttribute('aria-expanded', 'true')
      await expect(sidebar.locator('a[data-nav-id="customFields"]')).toBeVisible()
    })

    test('a folded section moves only when the member folds it', async ({ page, request }) => {
      // Every height animation of a folding section, from the first paint on.
      await page.addInitScript(() => {
        const w = window as unknown as { foldings: string[] }
        w.foldings = []
        document.addEventListener(
          'animationstart',
          (event) => {
            if (event.animationName.startsWith('collapsible')) w.foldings.push(event.animationName)
          },
          true,
        )
      })
      const foldings = () => page.evaluate(() => (window as unknown as { foldings: string[] }).foldings.length)
      const auth = await extractApiAuth(page)
      const group = await resolveActiveGroup(request, auth)
      await page.goto(`/g/${encodeURIComponent(group.slug)}/commodities`)
      await page.evaluate((key) => localStorage.setItem(key, JSON.stringify({ catalog: true, group: false })), OPEN_SECTIONS_KEY)
      await page.reload()
      await expect(page.getByTestId('commodities-search')).toBeVisible()
      await expect(page.getByTestId('sidebar-inbox-count')).toBeVisible()
      const sidebar = page.locator('[data-slot="sidebar"]').first()
      const catalog = sidebar.getByTestId('sidebar-catalog-group').locator('[data-slot="collapsible-content"]')
      const toggle = sidebar.getByRole('button', { name: 'Group', exact: true })
      const content = sidebar.getByTestId('sidebar-manage-group').locator('[data-slot="collapsible-content"]')
      // A section restored open is there from the start.
      await expect(catalog).toBeVisible()
      expect(await foldings()).toBe(0)

      expect(await animationsDuring(content, () => toggle.click())).toBeGreaterThan(0)
      await expect(toggle).toHaveAttribute('aria-expanded', 'true')
      // The clipping ends with the motion, so the rows' focus rings show.
      await expect.poll(() => content.evaluate((el) => getComputedStyle(el).overflow)).toBe('visible')
      expect(await animationsDuring(content, () => toggle.click())).toBeGreaterThan(0)
      await expect(content).toBeHidden()

      // The rail lists the folded rows at once and leaves them unclipped.
      const before = await foldings()
      const trigger = page.locator('[data-slot="sidebar-trigger"]').first()
      expect(await animationsDuring(content, () => trigger.click())).toBe(0)
      await expect(sidebar).toHaveAttribute('data-state', 'collapsed')
      await expect(content).toBeVisible()
      expect(await content.evaluate((el) => getComputedStyle(el).overflow)).toBe('visible')
      expect(await animationsDuring(content, () => trigger.click())).toBe(0)
      await expect(sidebar).toHaveAttribute('data-state', 'expanded')
      await expect(content).toBeHidden()
      expect(await foldings()).toBe(before)

      await page.emulateMedia({ reducedMotion: 'reduce' })
      expect(await animationsDuring(content, () => toggle.click())).toBe(0)
      await expect(content).toBeVisible()
      expect(await foldings()).toBe(before)
    })

    test.describe('in a list the member scrolled', () => {
      let auth: ApiAuth
      let group: Group

      test.beforeEach(async ({ page, request }) => {
        auth = await extractApiAuth(page)
        group = await createEstablishedGroup(request, auth)
        await page.goto(`/g/${encodeURIComponent(group.slug)}/commodities`)
        await expect(page.getByTestId('commodities-search')).toBeVisible()
        await expect(page.locator('[data-slot="sidebar"]').first().getByTestId('sidebar-saved-view')).toHaveCount(5)
      })

      test.afterEach(async ({ request }) => {
        await deleteGroup(request, auth, group)
      })

      test('a click on a folded section leaves the list where it was', async ({ page }) => {
        const sidebar = page.locator('[data-slot="sidebar"]').first()
        const nav = sidebar.getByTestId('sidebar-nav')
        await wheelDown(page, nav)
        const before = await settledScrollTop(nav)
        const toggle = sidebar.getByRole('button', { name: 'Catalog', exact: true })
        await toggle.click()
        await expect(toggle).toHaveAttribute('aria-expanded', 'true')
        expect(await settledScrollTop(nav)).toBe(before)
        await expectInSight(sidebar, toggle, 'Catalog')
      })

      test('Enter on a folded section leaves the focused label in sight', async ({ page }) => {
        const sidebar = page.locator('[data-slot="sidebar"]').first()
        const nav = sidebar.getByTestId('sidebar-nav')
        const toggle = sidebar.getByRole('button', { name: 'Group', exact: true })
        // Focus scrolls the list to the label, as Tab would.
        await toggle.focus()
        await expect(toggle).toBeFocused()
        const before = await settledScrollTop(nav)
        expect(before).toBeGreaterThan(0)
        await page.keyboard.press('Enter')
        await expect(toggle).toHaveAttribute('aria-expanded', 'true')
        expect(await settledScrollTop(nav)).toBe(before)
        await expect(toggle).toBeFocused()
        await expectInSight(sidebar, toggle, 'Group')
      })

      test('a search in the page leaves the list where it was', async ({ page }) => {
        const sidebar = page.locator('[data-slot="sidebar"]').first()
        const nav = sidebar.getByTestId('sidebar-nav')
        await wheelDown(page, nav)
        const before = await settledScrollTop(nav)
        await page.getByTestId('commodities-search').fill('Drill')
        await expect(page).toHaveURL(/[?&]q=Drill/)
        expect(await settledScrollTop(nav)).toBe(before)
      })
    })

    test('the collapsed rail lists every row and reveals the current one', async ({ page, request }) => {
      const auth = await extractApiAuth(page)
      const group = await resolveActiveGroup(request, auth)
      await page.goto(`/g/${encodeURIComponent(group.slug)}/trash`)
      const sidebar = page.locator('[data-slot="sidebar"]').first()
      await page.locator('[data-slot="sidebar-trigger"]').first().click()
      await expect(sidebar).toHaveAttribute('data-state', 'collapsed')
      const nav = sidebar.getByTestId('sidebar-nav')
      // The rail narrows with a transition.
      await expect.poll(async () => (await box(nav)).width).toBeLessThanOrEqual(64)
      for (const id of ['tags', 'customFields', 'members', 'trash', 'preferences']) {
        await expect(sidebar.locator(`a[data-nav-id="${id}"]`)).toHaveCount(1)
      }
      // The hidden section labels leave the tab order.
      await expect(sidebar.getByRole('button', { name: 'Catalog', exact: true })).toBeHidden()
      await expectRowInSight(sidebar, 'trash', 24)
      await expectFixedFooter(page, sidebar)
      // Every row in the rail is taller than the list at this height.
      expect(await nav.evaluate((el) => el.scrollHeight > el.clientHeight + 1)).toBe(true)
      await expect(nav).toHaveAttribute('data-overflow', /top|bottom|both/)
      // The fade alone shows the overflow in the rail.
      await expect(sidebar.getByTestId('sidebar-more')).toBeHidden()
    })
  })

  test.describe('on a phone', () => {
    test.use({ viewport: PHONE, hasTouch: true })

    test('the drawer keeps everyday pages first and reveals the current row', async ({ page, request }) => {
      const auth = await extractApiAuth(page)
      const group = await resolveActiveGroup(request, auth)
      const root = `/g/${encodeURIComponent(group.slug)}`
      await page.goto(`${root}/sellers`)
      await page.locator('[data-slot="sidebar-trigger"]').first().tap()
      const drawer = page.locator('[data-slot="sidebar"][data-mobile="true"]')
      await expect(drawer).toBeVisible()
      // The drawer slides in from the left.
      await expect.poll(async () => (await box(drawer)).x).toBeGreaterThanOrEqual(0)
      const drawerBox = await box(drawer)
      expect(drawerBox.x + drawerBox.width).toBeLessThanOrEqual(PHONE.width)
      await expect(drawer.locator('a[data-nav-id="sellers"]')).toHaveAttribute('aria-current', 'page')
      await expectRowInSight(drawer, 'sellers', 24)
      await expectFixedFooter(page, drawer)

      // Everyday pages sit at the top.
      await drawer.getByTestId('sidebar-nav').evaluate((el) => el.scrollTo({ top: 0 }))
      for (const id of ['items', 'locations', 'files', 'inbox']) await expectRowInSight(drawer, id)

      // A tap unfolds a section; a tap on a row opens it and closes the drawer.
      const group2 = drawer.getByRole('button', { name: 'Group', exact: true })
      await group2.tap()
      await expect(group2).toHaveAttribute('aria-expanded', 'true')
      await drawer.locator('a[data-nav-id="files"]').tap()
      await expect(page).toHaveURL(new RegExp(`${root}/files$`))
      await expect(drawer).toBeHidden()
    })
  })
})
