import * as fs from 'node:fs'
import * as path from 'node:path'

import { expect, type APIRequestContext, type Page } from '@playwright/test'

import { test } from '../fixtures/app-fixture.js'
import {
  createCommodityViaAPI,
  extractApiAuth,
  type ApiAuth,
} from './includes/commodities-api.js'
import { createGroup, deleteGroup, type Group } from './includes/temporary-group.js'

/**
 * #3300 — the backup wizard names the group and the real scope.
 *
 * A backup holds one group. The wizard, the confirmation, the finished
 * export, the list and the downloaded file name all say which group and
 * which scope, and the wizard says what each scope holds and leaves out.
 * Each test makes its own groups, so the exports and the names it checks
 * are its own.
 */

function headers(auth: ApiAuth): Record<string, string> {
  return {
    'Content-Type': 'application/vnd.api+json',
    Accept: 'application/vnd.api+json',
    Authorization: `Bearer ${auth.accessToken}`,
    'X-CSRF-Token': auth.csrfToken,
  }
}

function escapeRegExp(text: string): string {
  return text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
}

// The download name lowercases the group name and joins its words with
// dashes (go/backup/export/service_shared.go, exportDownloadName).
function downloadStem(groupName: string): string {
  return groupName.toLowerCase().replace(/ /g, '-')
}

async function uploadStandaloneFile(
  request: APIRequestContext,
  auth: ApiAuth,
  group: Group,
): Promise<void> {
  const resp = await request.post(`/api/v1/g/${encodeURIComponent(group.slug)}/uploads/file`, {
    headers: {
      Accept: 'application/vnd.api+json',
      Authorization: `Bearer ${auth.accessToken}`,
      'X-CSRF-Token': auth.csrfToken,
    },
    multipart: {
      file: {
        name: `backup-scope-${Date.now()}.pdf`,
        mimeType: 'application/pdf',
        buffer: fs.readFileSync(path.join('fixtures', 'files', 'manual.pdf')),
      },
    },
  })
  expect(resp.status(), await resp.text()).toBe(201)
}

async function createLocation(
  request: APIRequestContext,
  auth: ApiAuth,
  group: Group,
  name: string,
): Promise<string> {
  const resp = await request.post(`/api/v1/g/${encodeURIComponent(group.slug)}/locations`, {
    headers: headers(auth),
    data: { data: { type: 'locations', attributes: { name, address: 'Backup street 1' } } },
  })
  expect(resp.status(), await resp.text()).toBe(201)
  return (await resp.json()).data.id as string
}

async function createArea(
  request: APIRequestContext,
  auth: ApiAuth,
  group: Group,
  locationId: string,
  name: string,
): Promise<string> {
  const resp = await request.post(`/api/v1/g/${encodeURIComponent(group.slug)}/areas`, {
    headers: headers(auth),
    data: { data: { type: 'areas', attributes: { name, location_id: locationId } } },
  })
  expect(resp.status(), await resp.text()).toBe(201)
  return (await resp.json()).data.id as string
}

async function exportCounts(
  request: APIRequestContext,
  auth: ApiAuth,
  group: Group,
  exportId: string,
): Promise<Record<string, number>> {
  const resp = await request.get(
    `/api/v1/g/${encodeURIComponent(group.slug)}/exports/${encodeURIComponent(exportId)}`,
    { headers: headers(auth) },
  )
  expect(resp.status(), await resp.text()).toBe(200)
  const a = (await resp.json()).data.attributes
  return {
    locations: a.location_count,
    areas: a.area_count,
    items: a.commodity_count,
    files: a.file_count,
  }
}

async function waitForExportCompleted(page: Page): Promise<void> {
  await expect(page.getByTestId('page-export-detail')).toBeVisible({ timeout: 30_000 })
  await expect(page.getByTestId('export-detail-download')).toBeEnabled({ timeout: 60_000 })
}

test.describe('Backup scope names the group (#3300)', () => {
  let auth: ApiAuth
  const groups: Group[] = []

  test.beforeEach(async ({ page }) => {
    auth = await extractApiAuth(page)
  })

  test.afterEach(async ({ request }) => {
    while (groups.length > 0) {
      const group = groups.pop()
      if (group) await deleteGroup(request, auth, group)
    }
  })

  test('two groups: each backup names its own group in the wizard, the export, the list and the file', async ({
    page,
    request,
  }) => {
    const first = await createGroup(request, auth)
    groups.push(first)
    const second = await createGroup(request, auth)
    groups.push(second)

    for (const group of [first, second]) {
      await page.goto(`/g/${group.slug}/exports/new`)
      await expect(page.getByTestId('wizard-step-1-content')).toBeVisible()
      await expect(page.getByText(`Back up “${group.name}”.`, { exact: false })).toBeVisible()
      await expect(page.getByTestId('wizard-scope-legend')).toHaveText(
        `What to back up from “${group.name}”`,
      )
      await expect(page.getByTestId('wizard-scope-full_database')).toContainText(
        'Full group backup',
      )
      await expect(page.getByText('Full database')).toHaveCount(0)
      // The archive always holds the file contents, so there is no
      // attachments switch to get wrong.
      await expect(page.getByTestId('wizard-include-file-data')).toHaveCount(0)
      await expect(page.getByTestId('wizard-contents-files')).toContainText(
        'including standalone files',
      )
      await expect(page.getByTestId('wizard-contents-excluded')).toContainText(
        'anything in the Trash, item history, saved views and your other groups',
      )
      await expect(page.getByTestId('wizard-contents-link')).toHaveAttribute(
        'href',
        /\/backup-and-restore\/#what-a-backup-includes$/,
      )

      await page.getByTestId('wizard-next').click()
      await expect(page.getByTestId('wizard-step-2-content')).toBeVisible()
      await expect(page.getByTestId('wizard-summary-group')).toContainText(group.name)
      await expect(page.getByTestId('wizard-summary-type')).toContainText('Full group backup')
      await expect(page.getByTestId('wizard-summary-drafts')).toContainText('Included')
      await expect(page.getByTestId('wizard-description-hint')).toContainText(
        `Backup · ${group.name} · Full group backup · `,
      )
      // Leave the description blank: the server names the backup.
      await page.getByTestId('wizard-submit').click()

      await waitForExportCompleted(page)
      await expect(page.getByTestId('export-detail-group')).toContainText(group.name)
      await expect(page.getByTestId('export-detail-scope')).toContainText('Full group backup')
      await expect(
        page.getByText(
          new RegExp(`^Backup · ${escapeRegExp(group.name)} · Full group backup · .+ UTC$`),
        ),
      ).toBeVisible()
      await expect(page.getByTestId('export-detail-scope-note')).toContainText(
        'including standalone files and drafts',
      )

      const [download] = await Promise.all([
        page.waitForEvent('download'),
        page.getByTestId('export-detail-download').click(),
      ])
      expect(download.suggestedFilename()).toMatch(
        new RegExp(
          `^inventario-${escapeRegExp(downloadStem(group.name))}-full-group-backup-\\d{4}-\\d{2}-\\d{2}-\\d{4}\\.inb$`,
        ),
      )
    }

    // The second group's list names that group and holds only its backup.
    await page.goto(`/g/${second.slug}/exports`)
    await expect(page.getByTestId('page-exports')).toBeVisible()
    await expect(page.getByText(`Backups of “${second.name}”.`, { exact: false })).toBeVisible()
    const list = page.getByTestId('exports-list')
    await expect(list.locator('li')).toHaveCount(1)
    await expect(list).toContainText(`Backup · ${second.name} · Full group backup`)
    await expect(list).not.toContainText(first.name)
  })

  test('selected items: a picked location brings its areas and items, without standalone files or drafts', async ({
    page,
    request,
  }) => {
    const group = await createGroup(request, auth)
    groups.push(group)
    // The picked location holds an area with an item. Another location with
    // an area and an item, and a standalone file, stay out of the backup.
    const locationId = await createLocation(request, auth, group, `Attic ${Date.now()}`)
    const areaId = await createArea(request, auth, group, locationId, 'Shelf')
    await createCommodityViaAPI(request, auth, group.slug, { name: 'Desk lamp', areaId })
    const otherLocationId = await createLocation(request, auth, group, `Cellar ${Date.now()}`)
    const otherAreaId = await createArea(request, auth, group, otherLocationId, 'Rack')
    await createCommodityViaAPI(request, auth, group.slug, { name: 'Wine crate', areaId: otherAreaId })
    await uploadStandaloneFile(request, auth, group)

    await page.goto(`/g/${group.slug}/exports/new`)
    await expect(page.getByTestId('wizard-step-1-content')).toBeVisible()
    await page.getByTestId('wizard-scope-selected_items').click()
    await expect(page.getByTestId('wizard-contents')).toHaveAttribute('data-scope', 'selected_items')
    await expect(page.getByTestId('wizard-contents')).toContainText(
      'The locations you pick with all their areas and items',
    )
    await expect(page.getByTestId('wizard-contents-files')).toContainText(
      'Standalone files and drafts are not included.',
    )
    await page.getByTestId(`selected-items-picker-row-${locationId}`).click()
    await page.getByTestId('wizard-next').click()

    await expect(page.getByTestId('wizard-step-2-content')).toBeVisible()
    await expect(page.getByTestId('wizard-summary-group')).toContainText(group.name)
    await expect(page.getByTestId('wizard-summary-type')).toContainText('Selected items')
    await expect(page.getByTestId('wizard-summary-files')).toContainText(
      'Files of the picked locations and of their areas and items',
    )
    await expect(page.getByTestId('wizard-summary-drafts')).toContainText('Not included')
    await expect(page.getByTestId('wizard-description-hint')).toContainText(
      `Backup · ${group.name} · Selected items · `,
    )
    const description = `Attic only ${Date.now()}`
    await page.getByTestId('wizard-description').fill(description)
    await page.getByTestId('wizard-submit').click()

    await waitForExportCompleted(page)
    // The description the user typed is kept as typed.
    await expect(page.getByText(description, { exact: true })).toBeVisible()
    await expect(page.getByTestId('export-detail-group')).toContainText(group.name)
    await expect(page.getByTestId('export-detail-scope')).toContainText('1 selected item')
    await expect(page.getByTestId('export-detail-scope-note')).toContainText(
      'Standalone files and drafts are not included.',
    )
    // One location, its area and its item; no standalone file and nothing
    // of the other location.
    const exportId = new URL(page.url()).pathname.split('/').pop() ?? ''
    expect(await exportCounts(request, auth, group, exportId)).toEqual({
      locations: 1,
      areas: 1,
      items: 1,
      files: 0,
    })
    await expect(page.getByTestId('export-detail-counts')).toHaveText(
      /1\s*Locations\s*1\s*Areas\s*1\s*Items\s*0\s*Files/,
    )

    const [download] = await Promise.all([
      page.waitForEvent('download'),
      page.getByTestId('export-detail-download').click(),
    ])
    expect(download.suggestedFilename()).toMatch(
      new RegExp(
        `^inventario-${escapeRegExp(downloadStem(group.name))}-selected-items-backup-\\d{4}-\\d{2}-\\d{2}-\\d{4}\\.inb$`,
      ),
    )
  })

  test('attachments off: an export made through the API with include_file_data false still reports its file contents', async ({
    page,
    request,
  }) => {
    const group = await createGroup(request, auth)
    groups.push(group)
    await uploadStandaloneFile(request, auth, group)

    const description = `Attachments off ${Date.now()}`
    const created = await request.post(`/api/v1/g/${encodeURIComponent(group.slug)}/exports`, {
      headers: headers(auth),
      data: {
        data: {
          type: 'exports',
          attributes: { type: 'full_database', include_file_data: false, description },
        },
      },
    })
    expect(created.status(), await created.text()).toBe(201)
    const body = await created.json()
    // The server ignores the value and records what every backup holds.
    expect(body.data.attributes.include_file_data).toBe(true)
    const exportId = body.data.id as string

    await page.goto(`/g/${group.slug}/exports/${exportId}`)
    await waitForExportCompleted(page)
    await expect(page.getByText(description, { exact: true })).toBeVisible()
    await expect(page.getByTestId('export-detail-group')).toContainText(group.name)
    await expect(page.getByTestId('export-detail-scope')).toContainText('Full group backup')
    // The .inb exporter bundles the file whatever include_file_data said.
    await expect(page.getByTestId('export-detail-file-contents')).toContainText('Included')
    await expect(page.getByTestId('export-detail-counts')).toContainText('1')
  })
})
