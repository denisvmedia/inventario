import fs from 'node:fs'
import path from 'node:path'

import { expect } from '@playwright/test'

import { test } from '../fixtures/app-fixture.js'
import {
  createAreaViaAPI,
  deleteAreaViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  resolveActiveGroup,
} from './includes/commodities-api.js'
import { expectEntityFilesPanelCount } from './includes/uploads.js'

test.use({ hasTouch: true, viewport: { width: 375, height: 812 } })

test('inspect similar files by touch, attach them from the list and a preview, and remove the last links to an area', async ({
  page,
  request,
}) => {
  const auth = await extractApiAuth(page)
  const { slug } = await resolveActiveGroup(request, auth)
  const { locationId } = await ensureLocationAndArea(request, auth, slug)
  const name = `Workshop ${Date.now()}`
  const area = await createAreaViaAPI(request, auth, slug, locationId, name)
  const base = `/api/v1/g/${encodeURIComponent(slug)}`
  const headers = {
    Accept: 'application/vnd.api+json',
    Authorization: `Bearer ${auth.accessToken}`,
    'X-CSRF-Token': auth.csrfToken,
  }
  const ids: string[] = []
  try {
    for (const [fixture, mimeType] of [
      ['image.jpg', 'image/jpeg'],
      ['invoice.pdf', 'application/pdf'],
    ]) {
      const file = {
        name: name + path.extname(fixture),
        mimeType,
        buffer: fs.readFileSync(path.join('fixtures', 'files', fixture)),
      }
      const result = await request.post(`${base}/uploads/file`, { headers, multipart: { file } })
      expect(result.status()).toBe(201)
      ids.push((await result.json()).id)
    }
    const [image, pdf] = ids
    await page.goto(`/g/${encodeURIComponent(slug)}/areas/${area.id}`)
    const add = page.getByTestId('entity-files-panel-add')
    await add.tap()
    await page.getByTestId('entity-files-panel-attach').tap()
    await expect(page.getByTestId('files-upload-dialog')).toContainText(name)
    await page.keyboard.press('Escape')
    await add.tap()
    await page.getByTestId('entity-files-panel-attach-existing').tap()
    const picker = page.getByTestId('attach-existing-dialog')
    await expect(picker).toContainText(name)
    await picker.getByTestId('attach-existing-search').fill(name)
    await expect(picker.getByTestId(`attach-existing-row-${image}`)).toContainText(name + '.jpg')
    await expect(picker.getByTestId(`attach-existing-row-${pdf}`)).toContainText(name + '.pdf')
    const open = picker.getByTestId(`attach-existing-preview-${image}`)
    await open.tap()
    const preview = page.getByTestId('attach-existing-preview')
    await expect(preview).toContainText(name)
    await expect
      .poll(() =>
        preview
          .locator('img')
          .evaluate((img) => (img instanceof HTMLImageElement ? img.naturalWidth : 0)),
      )
      .toBeGreaterThan(0)
    await preview.getByTestId('attach-existing-expand').tap()
    await expect(preview.getByTestId('attach-existing-preview-attach')).toBeInViewport({ ratio: 1 })
    await preview.getByRole('button', { name: 'Close', exact: true }).tap()
    await expect(open).toBeFocused()
    await picker.getByTestId('attach-existing-view-list').tap()
    await expect(picker.getByTestId(`attach-existing-row-${image}`)).toHaveAttribute(
      'aria-current',
      'true',
    )
    await picker.getByTestId(`attach-existing-attach-${image}`).tap()
    await expect(picker.getByTestId(`attach-existing-attach-${image}`)).toHaveCount(0)
    await expect(picker.getByTestId(`attach-existing-attach-${pdf}`)).toBeEnabled()
    // A mouse click on Attach in the preview. WebKit leaves the focus on the
    // dialog rather than on the button; in no engine does it fall to <body>.
    await picker.getByTestId(`attach-existing-preview-${pdf}`).tap()
    await preview.getByTestId('attach-existing-preview-attach').click()
    await expect(preview.getByTestId('attach-existing-preview-attached')).toBeVisible()
    expect(await page.evaluate(() => document.activeElement === document.body)).toBe(false)
    await preview.getByRole('button', { name: 'Close', exact: true }).tap()
    await picker.getByTestId('attach-existing-done').tap()
    await expectEntityFilesPanelCount(page, 2)
    await expect(page.getByTestId('entity-files-panel-attach-existing')).toHaveText(
      'Choose from Files',
    )
    const sheet = page.getByTestId('file-detail-sheet')
    for (const id of [image, pdf]) {
      await page.getByTestId(`file-card-open-${id}`).tap()
      await expect(sheet).toBeVisible()
      await sheet.getByTestId(`file-link-remove-area-${area.id}`).tap()
      await page.getByTestId('detach-confirm').tap()
      await expect(page.getByTestId('detach-dialog')).toBeHidden()
      await page.keyboard.press('Escape')
      await expect(sheet).toBeHidden()
    }
    await expect(add).toBeVisible()
    await expectEntityFilesPanelCount(page, 0)
  } finally {
    for (const id of ids) await request.delete(`${base}/files/${id}`, { headers })
    await deleteAreaViaAPI(request, auth, slug, area.id)
  }
})
