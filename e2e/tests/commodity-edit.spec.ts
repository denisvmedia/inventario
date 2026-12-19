import { expect, type APIRequestContext, type Page } from '@playwright/test'

import { test } from '../fixtures/app-fixture.js'
import { navigateWithAuth } from './includes/auth.js'
import {
  createCommodityViaAPI,
  deleteCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  resolveActiveGroup,
  type ApiAuth,
  type ResolvedGroup,
} from './includes/commodities-api.js'

/**
 * Item history, the shared full-page editor and quick edits. The explicit
 * review sequence is tested in inbox.spec.ts.
 *
 * Every item is seeded through the API with a name carrying a suffix
 * unique to the run, so the list searched for that suffix holds exactly
 * them, in name order.
 */

function jsonHeaders(auth: ApiAuth): Record<string, string> {
  return {
    'Content-Type': 'application/vnd.api+json',
    Accept: 'application/vnd.api+json',
    Authorization: `Bearer ${auth.accessToken}`,
    'X-CSRF-Token': auth.csrfToken,
  }
}

async function itemAttrs(
  request: APIRequestContext,
  auth: ApiAuth,
  slug: string,
  id: string,
): Promise<Record<string, unknown>> {
  const resp = await request.get(
    `/api/v1/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(id)}`,
    { headers: jsonHeaders(auth) },
  )
  expect(resp.ok(), `GET /commodities/${id} → ${resp.status()}`).toBe(true)
  const body = (await resp.json()) as { data: { attributes: Record<string, unknown> } }
  return body.data.attributes
}

async function deleteTag(
  request: APIRequestContext,
  auth: ApiAuth,
  slug: string,
  tagSlug: string,
): Promise<void> {
  const base = `/api/v1/g/${encodeURIComponent(slug)}`
  const resp = await request.get(`${base}/tags?kind=commodity&per_page=100`, {
    headers: jsonHeaders(auth),
  })
  if (!resp.ok()) return
  const body = (await resp.json()) as { data?: Array<{ id: string; slug: string }> }
  for (const tag of body.data ?? []) {
    if (tag.slug !== tagSlug) continue
    await request.delete(`${base}/tags/${encodeURIComponent(tag.id)}?force=true`, {
      headers: jsonHeaders(auth),
    })
  }
}

interface Seeded {
  auth: ApiAuth
  group: ResolvedGroup
  suffix: string
  areaId: string
  ids: string[]
}

// Seeds one item per letter, named `Edit <letter> <suffix>`. Short names
// leave the suffix out, so renaming an item takes it out of the search.
async function seed(page: Page, request: APIRequestContext, letters: string[]): Promise<Seeded> {
  await navigateWithAuth(page, '/commodities')
  await expect(page.getByTestId('page-commodities')).toBeVisible()
  const auth = await extractApiAuth(page)
  const group = await resolveActiveGroup(request, auth)
  const { areaId } = await ensureLocationAndArea(request, auth, group.slug)
  // Parallel workers can seed within the same millisecond; the random part
  // keeps their searches apart.
  const suffix = `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 8)}`
  const ids: string[] = []
  for (const letter of letters) {
    const item = await createCommodityViaAPI(
      request,
      auth,
      group.slug,
      { name: `Edit ${letter} ${suffix}`, shortName: `edit-${letter.toLowerCase()}`, areaId },
      group.groupCurrency,
    )
    ids.push(item.id)
  }
  return { auth, group, suffix, ids, areaId }
}

async function cleanup(request: APIRequestContext, s: Seeded): Promise<void> {
  for (const id of s.ids) {
    await deleteCommodityViaAPI(request, s.auth, s.group.slug, id)
  }
}

test.describe('Item editing', () => {
  test('Quick view replaces itself with the editor and guards Back while dirty', async ({
    page,
    request,
  }) => {
    const s = await seed(page, request, ['A'])
    const [id] = s.ids
    const base = `/g/${encodeURIComponent(s.group.slug)}/commodities`
    try {
      await page.goto(`${base}?q=${s.suffix}&view=compact`)
      const list = page.url()
      const trigger = page.getByTestId('commodity-card-link')
      await trigger.click()
      const sheet = page.getByTestId('commodity-detail-sheet')
      await expect(sheet).toBeVisible()
      await expect(page.getByTestId('commodity-detail-pager')).toHaveCount(0)
      await page.getByTestId('commodity-detail-edit').click()
      await expect(page).toHaveURL(new RegExp(`/commodities/${id}/edit\\?from=`))
      await expect(sheet).toHaveCount(0)
      const form = page.getByTestId('commodity-edit-form')
      await expect(form).toBeVisible()
      await expect(page.getByTestId('commodity-edit-save-next')).toHaveCount(0)

      await page.locator('#edit-serial').fill('Edited serial')
      // The group menu and the palette issue router commands without a link click.
      await page.locator('.group-selector').click()
      await page.getByTestId('group-selector-settings').click()
      await page.getByTestId('unsaved-changes-keep-editing').click()
      await expect(page.locator('#edit-serial')).toHaveValue('Edited serial')
      await page.keyboard.press('ControlOrMeta+KeyK')
      const palette = page.getByTestId('command-palette')
      await palette.getByRole('combobox').fill(s.suffix)
      await palette.getByTestId('palette-search-handoff').click()
      await page.getByTestId('unsaved-changes-keep-editing').click()
      await expect(page.locator('#edit-serial')).toHaveValue('Edited serial')
      await page.goBack()
      await page.getByTestId('unsaved-changes-keep-editing').click({ timeout: 10000 })
      await expect(page.locator('#edit-serial')).toHaveValue('Edited serial')
      await page.goBack()
      await page.getByTestId('unsaved-changes-save').click({ timeout: 10000 })
      await expect(page).toHaveURL(list)
      await expect(sheet).toHaveCount(0)
      await expect(trigger).toBeFocused()
      expect((await itemAttrs(request, s.auth, s.group.slug, id)).serial_number).toBe(
        'Edited serial',
      )

      // Forward still leads to the canonical edit URL. Reload and Cancel
      // return directly to the list too, with no transient preview.
      await page.goForward()
      await expect(form).toBeVisible()
      await page.reload()
      await expect(page.locator('#edit-serial')).toHaveValue('Edited serial')
      await page.getByTestId('commodity-edit-cancel').click()
      await expect(page).toHaveURL(list)
      await expect(trigger).toBeFocused()
      await trigger.click()
      await expect(sheet).toBeVisible()
      await page.keyboard.press('Escape')
      await expect(page).toHaveURL(list)
      await expect(trigger).toBeFocused()
    } finally {
      await cleanup(request, s)
    }
  })

  for (const scope of ['commodities', 'areas']) {
    test(`Back restores page two of ${scope} and Forward opens full details`, async ({
      page,
      request,
    }) => {
      const s = await seed(
        page,
        request,
        Array.from({ length: 42 }, (_, i) => String(i).padStart(2, '0')),
      )
      const slug = encodeURIComponent(s.group.slug)
      const collection = scope === 'areas' ? `areas/${s.areaId}` : 'commodities'
      try {
        await page.setViewportSize({ width: 1100, height: 620 })
        await page.goto(`/g/${slug}/${collection}?q=${s.suffix}&sort=-name&view=list&page=2`)
        const rows = page.getByTestId('commodity-row-link')
        await expect(rows).toHaveCount(18)
        const trigger = rows.last()
        await trigger.scrollIntoViewIfNeeded()
        const top = await page.evaluate(() => window.scrollY)
        expect(top).toBeGreaterThan(0)
        const list = page.url()
        const sheet = page.getByTestId('commodity-detail-sheet')
        const detail = page.getByTestId('page-commodity-detail')
        await trigger.click()
        await expect(sheet).toBeVisible()
        await page.getByTestId('commodity-detail-view-full').click()
        await expect(detail).toBeVisible()
        const full = page.url()
        await page.goBack()
        await expect(page).toHaveURL(list)
        await expect(sheet).toHaveCount(0)
        await expect(trigger).toBeFocused()
        await expect.poll(() => page.evaluate(() => window.scrollY)).toBeCloseTo(top, 0)
        await page.goForward()
        await expect(page).toHaveURL(full)
        await expect(detail).toBeVisible()
        await expect(sheet).toHaveCount(0)
        await page.getByTestId('commodity-detail-edit').click()
        await expect(page.getByTestId('commodity-edit-form')).toBeVisible()
        await page.getByTestId('commodity-edit-save').click()
        await expect(page).toHaveURL(full)
        await page.getByTestId('commodity-detail-back').click()
        await expect(page).toHaveURL(list)
        await expect(trigger).toBeFocused()
        await expect.poll(() => page.evaluate(() => window.scrollY)).toBeCloseTo(top, 0)
      } finally {
        await cleanup(request, s)
      }
    })
  }

  test('Quick view keeps its controls visible and separate from the placement hint', async ({
    browserName,
    page,
    request,
  }) => {
    const s = await seed(page, request, [])
    const { id } = await createCommodityViaAPI(
      request,
      s.auth,
      s.group.slug,
      {
        name: `Quick view ${s.suffix} ${'Weather station '.repeat(8)}`,
        areaId: '',
        comments: 'Weather readings and calibration notes. '.repeat(22),
      },
      s.group.groupCurrency,
    )
    s.ids.push(id)
    try {
      await page.goto(
        `/g/${encodeURIComponent(s.group.slug)}/commodities?q=${s.suffix}&view=compact`,
      )
      const trigger = page.getByTestId('commodity-card-link')
      const list = page.url()
      for (const [width, height] of [
        [1280, 720],
        [320, 420],
        [640, 360],
      ]) {
        await page.setViewportSize({ width, height })
        await trigger.click()
        const sheet = page.getByTestId('commodity-detail-sheet')
        const header = page.getByTestId('commodity-preview-header')
        const body = page.getByTestId('commodity-preview-properties')
        const hint = sheet.getByTestId('assign-location-banner')
        const close = sheet.getByRole('button', { name: 'Close', exact: true })
        const dismiss = hint.getByRole('button', { name: 'Dismiss location suggestion' })
        await expect(header).toBeVisible()
        await expect(dismiss).toBeVisible()
        await expect(close).toBeVisible()
        await expect
          .poll(() =>
            sheet.evaluate((el) => el.getBoundingClientRect().right <= window.innerWidth + 1),
          )
          .toBe(true)
        const bounds = await close.boundingBox()
        expect(bounds!.y + bounds!.height).toBeLessThan((await hint.boundingBox())!.y)
        expect(await body.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(true)
        await dismiss.click()
        await expect(hint).toHaveCount(0)
        await expect(sheet).toBeVisible()
        // Tab all the way through the scrolling body, including the last
        // quick edit. It must not move the header or leave the sheet.
        const last = body.getByTestId('commodity-quick-edit-notes')
        await sheet.getByTestId('commodity-detail-edit').focus()
        for (
          let i = 0;
          i < 25 && !(await last.evaluate((el) => el === document.activeElement));
          i++
        ) {
          // macOS WebKit uses Option+Tab to include links and buttons.
          await page.keyboard.press(
            browserName === 'webkit' && process.platform === 'darwin' ? 'Alt+Tab' : 'Tab',
          )
        }
        await expect(last).toBeFocused()
        await expect(last).toBeInViewport()
        await body.evaluate((el) => {
          el.scrollTop = el.scrollHeight
        })
        expect(await body.evaluate((el) => el.scrollTop)).toBeGreaterThan(0)
        for (const control of [header, close, sheet.getByTestId('commodity-detail-view-full')]) {
          await expect(control).toBeInViewport({ ratio: 1 })
        }
        await close.click()
        await expect(page).toHaveURL(list)
        await expect(trigger).toBeFocused()
      }
      await trigger.click()
      await page.getByTestId('assign-location-banner-cta').click()
      await expect(page.locator('#quick-location')).toBeFocused()
      await page.getByTestId('commodity-quick-location-cancel').click()
      await page.getByTestId('commodity-detail-view-full').click()
      await expect(page.getByTestId('page-commodity-detail')).toBeVisible()
    } finally {
      await cleanup(request, s)
    }
  })

  test('Quick view slides out on Close, Escape and a click outside', async ({ page, request }) => {
    const s = await seed(page, request, ['A'])
    try {
      await page.goto(`/g/${encodeURIComponent(s.group.slug)}/commodities?q=${s.suffix}`)
      const list = page.url()
      const trigger = page.getByTestId('commodity-card-link')
      const sheet = page.getByTestId('commodity-detail-sheet')
      const name = `Edit A ${s.suffix}`
      const closers: [string, () => Promise<void>][] = [
        ['Close', () => sheet.getByRole('button', { name: 'Close', exact: true }).click()],
        ['Escape', () => page.keyboard.press('Escape')],
        ['a click outside', () => page.mouse.click(8, 300)],
      ]
      for (const [how, close] of closers) {
        await trigger.click()
        await expect(sheet.getByTestId('commodity-detail-name')).toHaveText(name)
        await expect.poll(() => sheet.evaluate((el) => el.getAnimations().length)).toBe(0)
        // Every frame from the close until the panel is gone.
        const frames = page.evaluate(
          () =>
            new Promise<{ state: string; overlay: string; moving: boolean; name: string; path: string }[]>(
              (resolve) => {
                const seen: { state: string; overlay: string; moving: boolean; name: string; path: string }[] = []
                const giveUp = performance.now() + 5_000
                const tick = () => {
                  const panel = document.querySelector('[data-testid="commodity-detail-sheet"]')
                  const overlay = document.querySelector('[data-slot="sheet-overlay"]')
                  seen.push({
                    state: panel?.getAttribute('data-state') ?? 'gone',
                    overlay: overlay?.getAttribute('data-state') ?? 'gone',
                    moving: (panel?.getAnimations().length ?? 0) > 0,
                    name: panel?.querySelector('[data-testid="commodity-detail-name"]')?.textContent ?? '',
                    path: location.pathname,
                  })
                  if (panel && performance.now() < giveUp) requestAnimationFrame(tick)
                  else resolve(seen)
                }
                requestAnimationFrame(tick)
              },
            ),
        )
        await close()
        const seen = await frames
        const closing = seen.filter((frame) => frame.state === 'closed')
        // The panel stays on the item while it slides out and the overlay
        // fades, and the list's URL returns once it is gone.
        expect(closing.length, `${how}: frames while closing`).toBeGreaterThan(0)
        expect(closing.some((frame) => frame.moving), `${how}: slide-out`).toBe(true)
        expect(closing.some((frame) => frame.overlay === 'closed'), `${how}: overlay fade`).toBe(true)
        expect(new Set(closing.map((frame) => frame.name)), `${how}: item shown`).toEqual(new Set([name]))
        expect(closing.every((frame) => frame.path.includes('/commodities/')), how).toBe(true)
        expect(seen.at(-1)?.state, how).toBe('gone')
        await expect(page).toHaveURL(list)
        await expect(trigger).toBeFocused()
      }
    } finally {
      await cleanup(request, s)
    }
  })

  test('amount prefixes stay centered across currencies, hints and field states', async ({
    page,
    request,
  }) => {
    const s = await seed(page, request, ['P'])
    try {
      await page.goto(`/g/${encodeURIComponent(s.group.slug)}/commodities/${s.ids[0]}/edit`)
      const value = page.locator('#edit-value')
      await value.fill('10000')
      for (const [width, height] of [
        [1280, 800],
        [375, 640],
        [640, 400],
      ]) {
        await page.setViewportSize({ width, height })
        for (const [code, symbol] of [
          ['CZK', 'Kč'],
          ['USD', '$'],
          ['EUR', '€'],
          ['CAD', 'CA$'],
        ]) {
          await page.locator('#edit-currency').click()
          await page.locator(`[data-currency-code="${code}"]`).click()
          await expect(page.locator('#edit-price').locator('..').locator('span')).toHaveText(symbol)
          const amounts = page.locator('#edit-price, #edit-value, #edit-converted-price')
          for (const amount of await amounts.all()) {
            const geometry = await amount.evaluate((input) => {
              const box = input.getBoundingClientRect()
              const prefix = input.previousElementSibling!.getBoundingClientRect()
              return {
                offset: Math.abs(prefix.top + prefix.height / 2 - box.top - box.height / 2),
                gap: box.left + parseFloat(getComputedStyle(input).paddingLeft) - prefix.right,
              }
            })
            expect(geometry.offset).toBeLessThanOrEqual(1)
            expect(geometry.gap).toBeGreaterThan(0)
          }
        }
      }
      await expect(value).toHaveValue('10000')
      await page.setViewportSize({ width: 320, height: 480 })
      // A foreign price without any equivalent value gives both fields
      // multiline errors. The boundary and the prefix must stay on the input.
      await page.locator('#edit-price').fill('100')
      await value.fill('')
      if (s.group.groupCurrency === 'CAD') {
        await page.locator('#edit-currency').click()
        await page.locator('[data-currency-code="EUR"]').click()
      }
      await page.locator('#edit-converted-price').fill('')
      await page.getByTestId('commodity-edit-save').click()
      await expect(value).toHaveAttribute('aria-invalid', 'true')
      await expect(page.getByTestId('commodity-edit-form').getByRole('alert').first()).toBeVisible()
      expect(
        await value.evaluate((input) => {
          const box = input.getBoundingClientRect()
          const prefix = input.previousElementSibling!.getBoundingClientRect()
          return Math.abs(prefix.top + prefix.height / 2 - box.top - box.height / 2)
        }),
      ).toBeLessThanOrEqual(1)
    } finally {
      await cleanup(request, s)
    }
  })

  test('All fields guards Back and a mobile save exits both editors', async ({ page, request }) => {
    page.setDefaultTimeout(15000)
    const s = await seed(page, request, ['Nested'])
    try {
      await page.goto(`/g/${encodeURIComponent(s.group.slug)}/commodities/${s.ids[0]}`)
      await page.getByTestId('commodity-detail-edit').click()
      await page.locator('#edit-serial').fill('Main editor')
      await page.getByTestId('commodity-edit-all-fields').click()
      await page.locator('#commodity-name').fill('Discard this')
      await page.goBack()
      await page.getByTestId('unsaved-changes-discard').click({ timeout: 10000 })
      await expect(page.getByTestId('commodity-form-dialog')).toHaveCount(0)
      await expect(page.locator('#edit-serial')).toHaveValue('Main editor')
      await expect(page.locator('#edit-name')).not.toHaveValue('Discard this')
      await page.setViewportSize({ width: 375, height: 640 })
      await page.getByTestId('commodity-edit-all-fields').click()
      await page.locator('#commodity-name').fill('Save this')
      await page.getByTestId('commodity-form-submit').click()
      await expect(page.getByTestId('commodity-edit-form')).toHaveCount(0)
      await expect(page.getByTestId('commodity-detail-name')).toHaveText('Save this')
      expect((await itemAttrs(request, s.auth, s.group.slug, s.ids[0])).serial_number).toBe(
        'Main editor',
      )
    } finally {
      await cleanup(request, s)
    }
  })

  test('quick edits on the Details tab save one field', async ({ page, request }) => {
    const s = await seed(page, request, ['Q'])
    const [id] = s.ids
    const tagLabel = `Quick ${s.suffix}`
    const tagSlug = `quick-${s.suffix}`
    try {
      await page.goto(`/g/${encodeURIComponent(s.group.slug)}/commodities/${id}`)
      await expect(page.getByTestId('page-commodity-detail')).toBeVisible()

      await page.getByTestId('commodity-quick-edit-tags').click()
      await page.getByTestId('commodity-quick-tags-palette-input').fill(tagLabel)
      await page.getByTestId('commodity-quick-tags-palette-input').press('Enter')
      await page.getByTestId('commodity-quick-tags-save').click()
      await expect(page.getByTestId('commodity-quick-tags')).toBeHidden()
      await expect(page.getByTestId('commodity-detail-tags')).toContainText(tagLabel)

      await page.getByTestId('commodity-quick-edit-notes').click()
      await page.getByTestId('commodity-quick-notes-input').fill('Keep the original box')
      await page.getByTestId('commodity-quick-notes-save').click()
      // The editor closes once the save is through.
      await expect(page.getByTestId('commodity-quick-notes')).toBeHidden()
      await expect(page.getByTestId('commodity-detail-notes')).toContainText(
        'Keep the original box',
      )

      const attrs = await itemAttrs(request, s.auth, s.group.slug, id)
      expect(attrs.tags).toEqual([tagSlug])
      expect(attrs.comments).toBe('Keep the original box')
      expect(attrs.name).toBe(`Edit Q ${s.suffix}`)
      // Quick edits never leave the read view.
      await expect(page).toHaveURL(new RegExp(`/commodities/${id}$`))
    } finally {
      await cleanup(request, s)
      await deleteTag(request, s.auth, s.group.slug, tagSlug)
    }
  })

  test('the dialog saves from a middle step', async ({ page, request }) => {
    const s = await seed(page, request, ['D'])
    const [id] = s.ids
    try {
      await page.goto(`/g/${encodeURIComponent(s.group.slug)}/commodities/${id}/edit`)
      await expect(page.getByTestId('commodity-edit-form')).toBeVisible()
      await page.getByTestId('commodity-edit-all-fields').click()
      const dialog = page.getByTestId('commodity-form-dialog')
      await expect(dialog).toBeVisible()

      // Every step is reachable from the stepper; Warranty is the third.
      await dialog.getByRole('button', { name: 'Warranty', exact: true }).click()
      await expect(page.getByTestId('commodity-form-warranty-step')).toBeVisible()
      await page.getByTestId('commodity-form-warranty-notes').fill('Two years, keep receipt')
      await page.getByTestId('commodity-form-submit').click()

      await expect(dialog).toBeHidden()
      await expect(page.getByTestId('commodity-edit-form')).toBeHidden()
      await expect(page).toHaveURL(new RegExp(`/commodities/${id}$`))
      expect((await itemAttrs(request, s.auth, s.group.slug, id)).warranty_notes).toBe(
        'Two years, keep receipt',
      )
    } finally {
      await cleanup(request, s)
    }
  })
})
