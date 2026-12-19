/**
 * The signed-in, no-group screen before the first group exists (#3296).
 *
 * The screen shows no figures: a new user has none, and example numbers
 * read as theirs. It keeps the create action readable on a phone in every
 * language, says how to join with an invitation, and keeps the group menu.
 * Creating the first group opens a genuinely empty group.
 *
 * The layout tests sign in as the seeded orphan user and change nothing.
 * The transition test registers a fresh user through an invitation link
 * (that skips the email verification) without accepting it, so the user
 * has no group. Afterwards it deletes the group the user created, the
 * user's account, and the admin's throwaway group with its unused
 * invitation; each deletion must succeed, so a run leaves nothing behind.
 */
import { expect, test, type APIRequestContext, type Page } from '@playwright/test'

import { login, ORPHAN_TEST_CREDENTIALS } from './includes/auth.js'
import { extractApiAuth, type ApiAuth } from './includes/commodities-api.js'
import { createGroup, deleteGroup } from './includes/temporary-group.js'

const TITLES: Record<string, string> = {
  en: 'Welcome to Inventario',
  cs: 'Vítejte v Inventario',
  ru: 'Добро пожаловать в Inventario',
}

function jsonApi(auth: ApiAuth): Record<string, string> {
  return {
    'Content-Type': 'application/vnd.api+json',
    Accept: 'application/vnd.api+json',
    Authorization: `Bearer ${auth.accessToken}`,
    'X-CSRF-Token': auth.csrfToken,
  }
}

async function useLanguage(page: Page, language: string) {
  await page.addInitScript((lng) => localStorage.setItem('inventario-language', lng), language)
  await page.route(
    (url) => url.pathname.endsWith('/api/v1/settings'),
    (route) =>
      route.request().method() === 'GET'
        ? route.fulfill({ json: { appearanceLanguage: language } })
        : route.continue(),
  )
}

async function expectInside(page: Page, testId: string, width: number) {
  const box = await page.getByTestId(testId).boundingBox()
  expect(box, testId).not.toBeNull()
  expect(box!.x, testId).toBeGreaterThanOrEqual(0)
  expect(box!.x + box!.width, testId).toBeLessThanOrEqual(width)
}

test.describe('No-group screen before the first group (#3296)', () => {
  for (const language of ['en', 'cs', 'ru']) {
    test(`shows no figures and keeps the create action readable at 360 px (${language})`, async ({
      page,
    }) => {
      await useLanguage(page, language)
      await page.setViewportSize({ width: 360, height: 800 })
      await page.goto('/login')
      await login(page, undefined, ORPHAN_TEST_CREDENTIALS)
      await expect(page).toHaveURL(/\/no-group$/, { timeout: 10000 })

      const view = page.getByTestId('no-group-view')
      await expect(view.locator('h1')).toHaveText(TITLES[language])
      // No figure, no claim about typical inventories, no arrow in text.
      await expect(page.getByTestId('no-group-teaser')).toHaveCount(0)
      const text = await view.innerText()
      expect(text).not.toMatch(/\d/)
      expect(text).not.toContain('→')

      // The primary action fits and its label is not cut off.
      const create = page.getByTestId('no-group-create-button')
      await expect(create).toBeVisible()
      await expectInside(page, 'no-group-create-button', 360)
      expect(await create.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(true)

      // The invitation hint stays, and so does the group menu in the
      // sidebar, which a phone opens from the top bar.
      await expect(page.getByTestId('no-group-invite')).toBeVisible()
      await expectInside(page, 'no-group-invite', 360)

      const overflow = await page.evaluate(
        () => document.documentElement.scrollWidth - document.documentElement.clientWidth,
      )
      expect(overflow).toBeLessThanOrEqual(0)

      await page.locator('[data-sidebar="trigger"]').first().click()
      await expect(page.locator('.group-selector').first()).toBeVisible()
    })
  }

  test('creating the first group opens an empty group', async ({ page, browser, request }) => {
    // An admin session to make the invitation the new user registers with.
    await page.goto('/login')
    await login(page)
    const adminAuth = await extractApiAuth(page)
    const inviter = await createGroup(request, adminAuth)
    const email = `first-group-${Date.now()}-${Math.random().toString(36).slice(2, 8)}@e2e.local`
    const password = 'FirstGroup-Pass-123'
    const context = await browser.newContext()
    let created: { id: string; name: string } | undefined
    let userAuth: ApiAuth | undefined
    try {
      const invite = await request.post(`/api/v1/groups/${inviter.id}/invites`, {
        headers: jsonApi(adminAuth),
      })
      expect(invite.status(), await invite.text()).toBe(201)
      const token = (await invite.json()).data.attributes.token as string
      const registered = await request.post('/api/v1/register', {
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        data: { email, password, name: 'First Group', invite_token: token },
      })
      expect(registered.status(), await registered.text()).toBe(200)

      const userPage = await context.newPage()
      await userPage.goto('/login')
      await login(userPage, undefined, { email, password })
      await expect(userPage).toHaveURL(/\/no-group$/, { timeout: 10000 })
      userAuth = await extractApiAuth(userPage)

      await userPage.getByTestId('no-group-create-button').click()
      await userPage.getByTestId('no-group-name-input').fill('First home')
      const response = userPage.waitForResponse(
        (r) => r.url().endsWith('/api/v1/groups') && r.request().method() === 'POST',
      )
      await userPage.getByTestId('no-group-submit').click()
      const body = await (await response).json()
      created = { id: body.data.id as string, name: 'First home' }
      const slug = body.data.attributes.slug as string

      await expect(userPage).toHaveURL(new RegExp(`/g/${slug}/commodities/?$`), { timeout: 10000 })
      await expect(userPage.getByTestId('commodities-empty')).toBeVisible()
      await expect(userPage.getByTestId('no-group-view')).toHaveCount(0)

      // The group's overview waits for real items instead of showing figures.
      await userPage.goto(`/g/${slug}/reports/analytics`)
      await expect(userPage.getByTestId('analytics-empty')).toBeVisible()
      await expect(userPage.getByTestId('dashboard-total-value')).toHaveCount(0)
    } finally {
      try {
        if (created && userAuth) {
          await deleteOwnGroup(request, userAuth, created, password)
        }
        if (userAuth) {
          await deleteOwnAccount(request, userAuth, password)
        }
      } finally {
        await context.close()
        await deleteGroup(request, adminAuth, inviter)
      }
    }
  })
})

async function deleteOwnGroup(
  request: APIRequestContext,
  auth: ApiAuth,
  group: { id: string; name: string },
  password: string,
) {
  const resp = await request.delete(`/api/v1/groups/${group.id}`, {
    headers: jsonApi(auth),
    data: { confirm_word: group.name, password },
  })
  expect(resp.ok(), `DELETE /groups/${group.id} → ${resp.status()} ${await resp.text()}`).toBe(true)
}

async function deleteOwnAccount(request: APIRequestContext, auth: ApiAuth, password: string) {
  const resp = await request.delete('/api/v1/auth/me', {
    headers: {
      'Content-Type': 'application/json',
      Accept: 'application/json',
      Authorization: `Bearer ${auth.accessToken}`,
      'X-CSRF-Token': auth.csrfToken,
    },
    data: { password },
  })
  expect(resp.status(), `DELETE /auth/me → ${await resp.text()}`).toBe(204)
}
