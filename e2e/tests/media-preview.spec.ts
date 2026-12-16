import { expect, type Locator, type Page } from '@playwright/test'

import { test } from '../fixtures/app-fixture.js'
import { extractApiAuth, resolveActiveGroup } from './includes/commodities-api.js'

// A short synthetic document with alternating page shapes lets the browser
// exercise real PDF.js layout and page transitions without an external file.
function mixedPdf() {
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 900] /Resources << >> >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 900 600] /Resources << >> >>',
  ]
  let pdf = '%PDF-1.4\n'
  const entries = objects.map((body, index) => {
    const offset = String(pdf.length).padStart(10, '0')
    pdf += `${index + 1} 0 obj\n${body}\nendobj\n`
    return offset + ' 00000 n \n'
  })
  const xref = pdf.length
  return Buffer.from(
    pdf +
      'xref\n0 5\n0000000000 65535 f \n' +
      entries.join('') +
      'trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n' +
      xref +
      '\n%%EOF\n',
  )
}

async function photo(page: Page, width: number, height: number) {
  const url = await page.evaluate(
    ([w, h]) => {
      const canvas = document.createElement('canvas')
      canvas.width = w
      canvas.height = h
      const context = canvas.getContext('2d')!
      if (w !== 140) {
        context.fillStyle = w === 4000 ? '#121212' : 'white'
        context.fillRect(0, 0, w, h)
      }
      context.fillStyle = 'black'
      context.fillRect(w / 4, h / 4, w / 2, h / 2)
      return canvas.toDataURL()
    },
    [width, height],
  )
  return Buffer.from(url.split(',')[1], 'base64')
}

async function openFile(page: Page, slug: string, id: string, mime: string, body?: Buffer) {
  const download = '/api/v1/test-media/' + id
  const url = download + '?disposition=inline'
  await page.route('**/api/v1/g/' + slug + '/files/' + id, (route) =>
    route.fulfill({
      json: {
        id,
        type: 'files',
        attributes: {
          title: 'Summer inventory ' + 'longfilename'.repeat(24),
          path: id,
          mime_type: mime,
          category: mime.startsWith('image/') ? 'images' : 'documents',
          description: 'Metadata '.repeat(400),
        },
        meta: { signed_urls: { [id]: { url: download, inline_url: url } } },
      },
    }),
  )
  if (body)
    await page.route('**' + download + '*', (route) => route.fulfill({ contentType: mime, body }))
  await page.goto('/g/' + slug + '/files/' + id)
  await expect(page.getByTestId('file-detail-sheet')).toBeVisible()
}

async function fitInside(element: Locator, container: Locator) {
  await expect
    .poll(async () => {
      const inner = await element.boundingBox()
      const outer = await container.boundingBox()
      return (
        !!inner &&
        !!outer &&
        inner.width > 0 &&
        inner.height > 0 &&
        inner.x >= outer.x - 1 &&
        inner.y >= outer.y - 1 &&
        inner.x + inner.width <= outer.x + outer.width + 1 &&
        inner.y + inner.height <= outer.y + outer.height + 1
      )
    })
    .toBe(true)
}

test('the file sheet fits tall images, mixed PDF pages and unsupported files on short screens', async ({
  page,
  request,
}) => {
  const { slug } = await resolveActiveGroup(request, await extractApiAuth(page))
  const sheet = page.getByTestId('file-detail-sheet')
  await page.setViewportSize({ width: 1024, height: 600 })
  await openFile(page, slug, 'scan', 'image/png', await photo(page, 450, 7000))
  const image = page.getByTestId('file-preview-image')
  await expect(image).toHaveAttribute('src', /disposition=inline/)
  await expect(image).toHaveCSS('object-fit', 'contain')
  const trigger = page.getByTestId('file-preview-image-trigger')
  const indicator = trigger.locator('span').last()
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await image.hover()
  await expect(indicator).toHaveCSS('opacity', '1')
  await expect(indicator).toHaveCSS('transition-duration', '0s')
  await page.mouse.move(2, 2)
  // Switch input modality first. WebKit skips buttons in its default Tab order.
  await page.keyboard.press('Tab')
  await trigger.focus()
  await expect(trigger).toBeFocused()
  await expect(indicator).toHaveCSS('opacity', '1')
  await fitInside(image, sheet)
  await page.setViewportSize({ width: 740, height: 360 })
  await fitInside(image, sheet)
  await fitInside(page.getByTestId('file-detail-download'), sheet)
  await image.click()
  await expect(page.getByTestId('image-viewer-img')).toHaveAttribute('src', /disposition=inline/)
  await page.keyboard.press('Escape')
  await expect(sheet).toBeVisible()
  await openFile(page, slug, 'manual', 'application/pdf', mixedPdf())
  const canvas = page.getByTestId('pdf-viewer-canvas')
  const scroll = page.getByTestId('pdf-viewer-scroll')
  const fitPage = async (ratio: number) => {
    await expect
      .poll(async () => {
        const b = await canvas.boundingBox()
        return b ? b.width / b.height : 0
      })
      .toBeCloseTo(ratio, 1)
    await fitInside(canvas, scroll)
    await fitInside(scroll, sheet)
    await fitInside(page.getByTestId('pdf-viewer-fullscreen'), sheet)
    await expect.poll(() => scroll.evaluate((el) => el.scrollHeight - el.clientHeight)).toBe(0)
  }
  await fitPage(2 / 3)
  await page.getByTestId('pdf-viewer-next').click()
  await fitPage(3 / 2)
  await page.setViewportSize({ width: 390, height: 844 })
  await fitPage(3 / 2)
  await page.getByTestId('pdf-viewer-fullscreen').click()
  await expect(page.getByTestId('pdf-full-page-2')).toBeVisible()
  await page.getByTestId('pdf-full-prev').click()
  await expect(page.getByTestId('pdf-full-page-1')).toBeVisible()
  await page.getByTestId('pdf-full-close').click()
  await expect(page.getByTestId('pdf-viewer-page-info')).toHaveText('1 / 2')
  await fitPage(2 / 3)
  await openFile(page, slug, 'archive', 'application/octet-stream')
  await expect(page.getByTestId('file-detail-no-preview')).toBeVisible()
  await expect(page.getByTestId('file-detail-open')).toHaveCount(0)
  await fitInside(page.getByTestId('file-detail-download'), sheet)
})

test('photo Fit, manual zoom and bounded drag use the visible viewport', async ({
  page,
  request,
}) => {
  const { slug } = await resolveActiveGroup(request, await extractApiAuth(page))
  for (const [width, height] of [
    [4000, 6000],
    [7700, 360],
    [450, 7000],
    [140, 90],
  ]) {
    await page.setViewportSize({ width: 1280, height: 768 })
    await openFile(page, slug, 'photo-' + width, 'image/png', await photo(page, width, height))
    await page.getByTestId('file-preview-image-trigger').click()
    const image = page.getByTestId('image-viewer-img')
    const viewport = page.getByTestId('image-viewer-viewport')
    await expect.poll(() => image.evaluate((el: HTMLImageElement) => el.naturalWidth)).toBe(width)
    for (const size of [
      { width: 1280, height: 768 },
      { width: 390, height: 568 },
    ]) {
      await page.setViewportSize(size)
      await fitInside(image, viewport)
      // Measure both boxes after the dialog's opening transition.
      await expect
        .poll(async () => {
          const area = (await viewport.boundingBox())!
          const fit = Math.min(1, area.height / height, area.width / width)
          return Math.abs((await image.boundingBox())!.width - width * fit)
        })
        .toBeLessThan(1)
    }
    await page.getByTestId('image-viewer-reset').click()
    await expect(page.getByTestId('image-viewer-zoom-level')).toHaveText('100%')
    if (width === 4000) {
      // Keep every pointer event inside the viewport. Firefox clips
      // coordinates that extend outside the browser window.
      for (let step = 0; step < 8; step++) await page.keyboard.press('-')
      await expect(page.getByTestId('image-viewer-zoom-level')).toHaveText('20%')
      const box = (await viewport.boundingBox())!
      const start = { x: box.x + 15, y: box.y + 15 }
      const end = { x: box.x + box.width - 15, y: box.y + box.height - 15 }
      for (const [from, to] of [
        [end, start],
        [start, end],
      ]) {
        for (let drag = 0; drag < 4; drag++) {
          await page.mouse.move(from.x, from.y)
          await page.mouse.down()
          await page.mouse.move(to.x, to.y)
          await page.mouse.up()
        }
        const actual = (await image.boundingBox())!
        expect(actual.x).toBeCloseTo(box.x + (to === end ? 0 : box.width - actual.width), 0)
        expect(actual.y).toBeCloseTo(box.y + (to === end ? 0 : box.height - actual.height), 0)
      }
    }
    await page.keyboard.press('f')
    await fitInside(image, viewport)
    await page.keyboard.press('Escape')
  }
})
