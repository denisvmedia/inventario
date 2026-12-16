import { expect, type APIRequestContext } from '@playwright/test'
import type { ApiAuth } from './commodities-api.js'

const ADMIN_PASSWORD = 'TestPassword123'

export interface Group {
  id: string
  name: string
  slug: string
}

function headers(auth: ApiAuth): Record<string, string> {
  return {
    'Content-Type': 'application/vnd.api+json',
    Accept: 'application/vnd.api+json',
    Authorization: `Bearer ${auth.accessToken}`,
    'X-CSRF-Token': auth.csrfToken,
  }
}

export async function createGroup(request: APIRequestContext, auth: ApiAuth): Promise<Group> {
  const name = `Empty inventory ${Date.now()}-${Math.random().toString(36).slice(2, 8)}`
  const resp = await request.post('/api/v1/groups', {
    headers: headers(auth),
    data: { data: { type: 'groups', attributes: { name, icon: '🧪' } } },
  })
  expect(resp.status(), await resp.text()).toBe(201)
  const body = await resp.json()
  return { id: body.data.id as string, name, slug: body.data.attributes.slug as string }
}

export async function deleteGroup(request: APIRequestContext, auth: ApiAuth, group: Group) {
  await request.delete(`/api/v1/groups/${group.id}`, {
    headers: headers(auth),
    data: { confirm_word: group.name, password: ADMIN_PASSWORD },
  })
}
