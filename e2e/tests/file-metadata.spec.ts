import { readFileSync } from 'node:fs'
import { join } from 'node:path'

import { expect } from '@playwright/test'

import { test } from '../fixtures/app-fixture.js'
import {
  createCommodityViaAPI,
  deleteCommodityViaAPI,
  ensureLocationAndArea,
  extractApiAuth,
  resolveActiveGroup,
} from './includes/commodities-api.js'

// Generate the page tree and the PDF's fixed-width byte offsets together.
function twoPagePdf(withProperties: boolean) {
  const page = '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 220 310] /Resources << >> >>'
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
    page,
    page,
  ]
  if (withProperties) {
    objects.push(
      "<< /Title (Original document) /Author (Sample Author) /CreationDate (D:20200203040506) /ModDate (D:20241112010203+03'00') >>",
    )
  }
  let pdf = '%PDF-1.6\n'
  let xref = `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`
  objects.forEach((value, i) => {
    xref += String(pdf.length).padStart(10, '0') + ' 00000 n \n'
    pdf += `${i + 1} 0 obj\n${value}\nendobj\n`
  })
  const info = withProperties ? '/Info 5 0 R ' : ''
  return Buffer.from(
    `${pdf}${xref}trailer\n<< /Size ${objects.length + 1} /Root 1 0 R ${info}>>\nstartxref\n${pdf.length}\n%%EOF\n`,
  )
}

// All fixtures are synthetic. The JPEG contains a rotated 32x16 color
// block and an invented GPS point. The two two-page PDFs differ only in
// whether they have a document information dictionary.
test('original metadata is opt-in from linked files and the Files page', async ({ page, request }) => {
  const auth = await extractApiAuth(page)
  const { slug, groupCurrency } = await resolveActiveGroup(request, auth)
  const { areaId } = await ensureLocationAndArea(request, auth, slug)
  const run = Date.now()
  const item = await createCommodityViaAPI(
    request,
    auth,
    slug,
    { name: `Metadata ${run}`, areaId },
    groupCurrency,
  )
  const base = `/api/v1/g/${encodeURIComponent(slug)}`
  const headers = {
    Accept: 'application/vnd.api+json',
    Authorization: `Bearer ${auth.accessToken}`,
    'X-CSRF-Token': auth.csrfToken,
  }
  const ids: string[] = []
  async function upload(name: string, mimeType: string) {
    const data =
      mimeType === 'application/pdf'
        ? twoPagePdf(name === 'props.pdf')
        : readFileSync(join('fixtures', 'metadata', name))
    const response = await request.post(`${base}/uploads/file`, {
      headers,
      multipart: {
        file: {
          name: `inventory-${run}-${name}`,
          mimeType,
          buffer: Buffer.concat([data, Buffer.from(`\n% e2e ${run}\n`)]),
        },
      },
    })
    expect(response.status()).toBe(201)
    const { id } = (await response.json()) as { id: string }
    ids.push(id)
    return id
  }
  const open = page.getByTestId('original-metadata')
  const dialog = page.getByRole('dialog', { name: 'Original file metadata', exact: true })
  try {
    const photo = await upload('gps.jpg', 'image/jpeg')
    const linked = await request.post(`${base}/files/${photo}/links`, {
      headers: { ...headers, 'Content-Type': 'application/vnd.api+json' },
      data: {
        data: {
          type: 'file-links',
          attributes: { entity_type: 'commodity', entity_id: item.id, meta: 'images' },
        },
      },
    })
    expect(linked.ok()).toBeTruthy()
    await page.goto(`/g/${slug}/commodities/${item.id}`)
    await page.getByTestId('commodity-detail-tab-files').click()
    await page
      .getByTestId(`file-card-open-${photo}`)
      .or(page.getByTestId(`file-row-${photo}`))
      .click()
    await expect(page.getByTestId('file-preview-image')).toBeVisible()
    await expect(dialog).toHaveCount(0)
    await open.focus()
    await page.keyboard.press('Enter')
    await expect(dialog).toContainText('32 × 16 px')
    await expect(dialog).toContainText('6 · 90° clockwise')
    await expect(dialog).toContainText('Camera A')
    await expect(dialog).toContainText('2022:03:04 12:34:56.120 (time zone unknown)')
    await expect(dialog).not.toContainText('0.5°')
    await dialog.getByRole('button', { name: 'Show coordinates' }).click()
    await expect(dialog).toContainText('0.5° N, 0.75° W')
    await page.keyboard.press('Escape')
    await expect(dialog).toBeHidden()
    await expect(open).toBeFocused()
    await open.click()
    await expect(dialog.getByRole('button', { name: 'Show coordinates' })).toBeVisible()
    await expect(dialog).not.toContainText('0.5°')

    await page.setViewportSize({ width: 360, height: 640 })
    for (const name of ['props.pdf', 'plain.pdf']) {
      const pdf = await upload(name, 'application/pdf')
      await page.goto(`/g/${slug}/files/${pdf}`)
      await expect(page.getByTestId('file-detail-filename')).toContainText(`inventory-${run}-${name}`)
      await open.click()
      await expect(dialog.getByText('2', { exact: true })).toBeVisible()
      if (name === 'props.pdf') {
        await expect(dialog).toContainText('Original document')
        await expect(dialog).toContainText('Sample Author')
        await expect(dialog).toContainText('D:20200203040506 (time zone unknown)')
        await expect(dialog).toContainText("D:20241112010203+03'00'")
        await expect(dialog.getByText('(time zone unknown)')).toHaveCount(1)
      } else {
        await expect(dialog.getByText('Not recorded')).toHaveCount(4)
      }
      expect(await dialog.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(true)
      await page.keyboard.press('Escape')
      await expect(open).toBeVisible()
    }
  } finally {
    for (const id of ids) await request.delete(`${base}/files/${id}`, { headers })
    await deleteCommodityViaAPI(request, auth, slug, item.id)
  }
})
