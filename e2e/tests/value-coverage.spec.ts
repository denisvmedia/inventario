/**
 * The item count includes drafts and items no longer in use; the estimated
 * value covers only reviewed items in use (#3303). Reports & Analytics and
 * the profile say which items each number covers, tell "nothing to value",
 * an unknown value and a genuine zero apart, and link to the items the
 * value leaves out.
 *
 * The spec works in a throwaway group so the counts are exact.
 */
import { expect, type APIRequestContext } from '@playwright/test'

import { test } from '../fixtures/app-fixture.js'
import { ensureLocationAndArea, extractApiAuth, type ApiAuth } from './includes/commodities-api.js'
import { createGroup, deleteGroup } from './includes/temporary-group.js'

async function seedItem(
  request: APIRequestContext,
  auth: ApiAuth,
  slug: string,
  areaId: string,
  name: string,
  attrs: Record<string, unknown>,
): Promise<string> {
  const resp = await request.post(`/api/v1/g/${encodeURIComponent(slug)}/commodities`, {
    headers: {
      Authorization: `Bearer ${auth.accessToken}`,
      'X-CSRF-Token': auth.csrfToken,
      'Content-Type': 'application/vnd.api+json',
      Accept: 'application/vnd.api+json',
    },
    data: {
      data: {
        type: 'commodities',
        attributes: {
          name,
          short_name: name.slice(0, 20),
          type: 'other',
          status: 'in_use',
          area_id: areaId,
          count: 1,
          original_price_currency: 'USD',
          draft: false,
          ...attrs,
        },
      },
    },
  })
  expect(resp.ok(), `POST /commodities → ${resp.status()} ${await resp.text()}`).toBe(true)
  const body = (await resp.json()) as { data: { id: string } }
  return body.data.id
}

test.describe('What the estimated value covers (#3303)', () => {
  test('explains drafts, inactive items, a missing value and a zero price', async ({
    page,
    request,
  }) => {
    const auth = await extractApiAuth(page)
    const group = await createGroup(request, auth)
    const reports = `/g/${encodeURIComponent(group.slug)}/reports/analytics`
    try {
      const { areaId } = await ensureLocationAndArea(request, auth, group.slug)

      // Only a priced draft: the item counts, the value has nothing to sum.
      const draftId = await seedItem(request, auth, group.slug, areaId, 'Kettle', {
        draft: true,
        original_price: '120',
        current_price: '85',
        purchase_date: '2026-01-01',
      })
      await page.goto(reports)
      const value = page.getByTestId('dashboard-total-value')
      await expect(page.getByTestId('dashboard-commodities-count')).toContainText('1')
      await expect(value).toContainText('—')
      await expect(value).not.toContainText('$0')
      await expect(value).toContainText('No items in use to value yet')
      const note = page.getByTestId('dashboard-value-note')
      await expect(note).toContainText('Not in the estimated value: 1 item to review.')
      await expect(note.getByRole('link', { name: 'Show items not in use' })).toHaveCount(0)

      // Review the draft from the note; the total picks it up.
      await note.getByRole('link', { name: 'Review items' }).click()
      await expect(page).toHaveURL(/\/inbox\?reason=item_draft$/)
      await page.getByTestId(`inbox-review-${draftId}`).click()
      await expect(page.getByTestId(`inbox-review-${draftId}`)).toHaveCount(0)
      await page.goto(reports)
      await expect(value).toContainText('$85')
      await expect(value).toContainText('Current value or purchase price of 1 item')
      await expect(page.getByTestId('dashboard-value-note')).toHaveCount(0)

      // Mixed: another draft, a lost item that is still a draft, a sold
      // item, a gift with no value and an item bought for nothing.
      await seedItem(request, auth, group.slug, areaId, 'Lamp', {
        draft: true,
        current_price: '18',
      })
      await seedItem(request, auth, group.slug, areaId, 'Lost scooter', {
        draft: true,
        status: 'lost',
        status_date: '2026-11-20',
        current_price: '90',
      })
      await seedItem(request, auth, group.slug, areaId, 'Old bike', {
        status: 'sold',
        status_date: '2026-11-26',
        original_price: '300',
        purchase_date: '2024-01-01',
      })
      await seedItem(request, auth, group.slug, areaId, 'Gift', {})
      await seedItem(request, auth, group.slug, areaId, 'Free chair', {
        original_price: '0',
        purchase_date: '2026-02-01',
      })
      await page.reload()
      await expect(page.getByTestId('dashboard-commodities-count')).toContainText('6')
      // 85 + 0: the zero counts as a value, the gift is left out by name.
      await expect(value).toContainText('$85')
      await expect(value).toContainText('Excludes 1 item without a value')
      await expect(note).toContainText(
        'Not in the estimated value: 2 items to review · 1 item not in use.',
      )

      // The inactive link opens exactly the one item the note counts: the
      // sold item, not the lost draft and not the items in use.
      await note.getByRole('link', { name: 'Show items not in use' }).click()
      await expect(page).toHaveURL(/\/commodities\?/)
      await expect(page.getByText('Old bike').first()).toBeVisible()
      await expect(page.getByText('Lost scooter')).toHaveCount(0)
      await expect(page.getByText('Free chair')).toHaveCount(0)

      // The profile says the same.
      await page.goto(`/profile?g=${encodeURIComponent(group.slug)}`)
      await expect(page.getByTestId('profile-stat-est-value-value')).toContainText('$85')
      await expect(page.getByTestId('profile-stat-est-value-note')).toContainText(
        'Excludes 1 item without a value',
      )
      await expect(page.getByTestId('profile-value-note')).toContainText(
        'Not in the estimated value: 2 items to review · 1 item not in use.',
      )
    } finally {
      await deleteGroup(request, auth, group)
    }
  })

  const noteText: Record<string, string> = {
    en: 'Not in the estimated value',
    cs: 'Do odhadované hodnoty se nepočítá',
    ru: 'В оценочную стоимость не входят',
  }
  for (const language of ['en', 'cs', 'ru']) {
    test(`keeps the note inside its card at 360 px (${language})`, async ({ page, request }) => {
      const auth = await extractApiAuth(page)
      const group = await createGroup(request, auth)
      try {
        const { areaId } = await ensureLocationAndArea(request, auth, group.slug)
        await seedItem(request, auth, group.slug, areaId, 'Kettle', {
          draft: true,
          current_price: '85',
        })
        await seedItem(request, auth, group.slug, areaId, 'Old bike', {
          status: 'sold',
          status_date: '2026-11-26',
          original_price: '300',
          purchase_date: '2024-01-01',
        })
        await page.addInitScript(
          (lng) => localStorage.setItem('inventario-language', lng),
          language,
        )
        await page.route('**/api/v1/g/*/settings', async (route) => {
          const response = await route.fetch()
          await route.fulfill({
            response,
            json: { ...(await response.json()), appearanceLanguage: language },
          })
        })
        await page.setViewportSize({ width: 360, height: 800 })
        await page.goto(`/g/${encodeURIComponent(group.slug)}/reports/analytics`)
        const note = page.getByTestId('dashboard-value-note')
        await expect(note).toContainText(noteText[language])
        await note.scrollIntoViewIfNeeded()
        const card = await note.boundingBox()
        expect(card).not.toBeNull()
        for (const id of ['dashboard-value-note-drafts', 'dashboard-value-note-inactive']) {
          const box = await page.getByTestId(id).boundingBox()
          expect(box, id).not.toBeNull()
          expect(box!.x, id).toBeGreaterThanOrEqual(card!.x)
          expect(box!.x + box!.width, id).toBeLessThanOrEqual(card!.x + card!.width)
        }
        const overflow = await page.evaluate(
          () => document.documentElement.scrollWidth - document.documentElement.clientWidth,
        )
        expect(overflow).toBeLessThanOrEqual(0)
      } finally {
        await deleteGroup(request, auth, group)
      }
    })
  }
})
