import { beforeEach, describe, expect, it } from "vitest"
import { http as msw, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { GroupSettingsPage } from "@/pages/groups/GroupSettingsPage"
import { AuthProvider } from "@/features/auth/AuthContext"
import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"

const api = (path: string) => `${window.location.origin}/api/v1${path}`

function renderSettings(initial = "/groups/g1/settings?section=ai") {
  setAccessToken("good-token")
  return renderWithProviders({
    initialPath: initial,
    routes: (
      <Route
        path="/groups/:groupId/settings"
        element={
          <AuthProvider>
            <GroupProvider>
              <ConfirmProvider>
                <GroupSettingsPage />
              </ConfirmProvider>
            </GroupProvider>
          </AuthProvider>
        }
      />
    ),
  })
}

interface AIState {
  revision: number
  mode: "inherit" | "custom" | "off"
  allowed: boolean
  source: string
  inherited_source: string
  providers: unknown[]
}

// A server holding one group and its AI settings; PUT stores the mode.
function groupBackend(role: "admin" | "user", ai: Partial<AIState> = {}) {
  const state = {
    ai: {
      revision: 0,
      mode: "inherit",
      allowed: true,
      source: "server",
      inherited_source: "server",
      providers: [],
      ...ai,
    } as AIState,
    puts: [] as unknown[],
    deliveryScan: false,
    deliveryPuts: [] as boolean[],
  }
  const attrs = { id: "g1", slug: "household", name: "Household", group_currency: "USD" }
  const handlers = [
    msw.get(api("/auth/me"), () =>
      HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
    ),
    msw.get(api("/groups"), () =>
      HttpResponse.json({ data: [{ id: "g1", type: "groups", attributes: attrs }] })
    ),
    msw.get(api("/groups/g1"), () =>
      HttpResponse.json({ data: { id: "g1", type: "groups", attributes: attrs } })
    ),
    msw.get(api("/groups/g1/members"), () =>
      HttpResponse.json({
        data: [
          {
            id: "m1",
            type: "memberships",
            attributes: { id: "m1", group_id: "g1", member_user_id: "u1", role },
          },
        ],
      })
    ),
    msw.get(api("/groups/g1/ai-vision"), () => HttpResponse.json({ data: state.ai })),
    msw.get(api("/groups/g1/ai-vision/delivered-documents"), () =>
      HttpResponse.json({
        data: {
          available: ["group", "tenant", "server"].includes(state.ai.source),
          enabled: state.deliveryScan,
        },
      })
    ),
    msw.put(api("/groups/g1/ai-vision/delivered-documents"), async ({ request }) => {
      const { enabled } = (await request.json()) as { enabled: boolean }
      state.deliveryPuts.push(enabled)
      state.deliveryScan = enabled
      return HttpResponse.json({ data: { available: true, enabled } })
    }),
    msw.put(api("/groups/g1/ai-vision"), async ({ request }) => {
      const body = (await request.json()) as { revision: number; mode: AIState["mode"] }
      state.puts.push(body)
      state.ai = {
        ...state.ai,
        revision: body.revision + 1,
        mode: body.mode,
        source: body.mode === "off" ? "group_off" : state.ai.inherited_source,
      }
      return HttpResponse.json({ data: state.ai })
    }),
  ]
  return { state, handlers }
}

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
})

describe("<GroupSettingsPage /> — AI (#3169)", () => {
  it("lets a group admin enable scanning for delivered documents", async () => {
    const backend = groupBackend("admin")
    server.use(...backend.handlers)
    const user = userEvent.setup()
    renderSettings()

    const toggle = await screen.findByRole("switch", { name: "Scan documents from other systems" })
    expect(toggle).not.toBeChecked()
    await user.click(toggle)
    await waitFor(() => expect(toggle).toBeChecked())
    expect(backend.state.deliveryPuts).toEqual([true])
  })

  it("lets a group admin turn AI scanning off in the group", async () => {
    const backend = groupBackend("admin")
    server.use(...backend.handlers)
    const user = userEvent.setup()
    renderSettings()

    expect(await screen.findByTestId("ai-vision-source-inherited-server")).toHaveTextContent(
      "This group uses the AI provider set up for the whole server"
    )
    expect(screen.getByLabelText(/Use the organization's setting/)).toBeChecked()
    await user.click(screen.getByLabelText(/^Off/))
    await user.click(screen.getByTestId("ai-vision-save"))

    await waitFor(() =>
      expect(backend.state.puts).toEqual([{ revision: 0, mode: "off", providers: [] }])
    )
    expect(await screen.findByTestId("ai-vision-source-group-off")).toHaveTextContent(
      "AI scanning is turned off in this group"
    )
    await waitFor(() =>
      expect(
        screen.queryByRole("switch", { name: "Scan documents from other systems" })
      ).not.toBeInTheDocument()
    )
  })

  it("says so when the organization does not let groups set their own", async () => {
    const backend = groupBackend("admin", { allowed: false })
    server.use(...backend.handlers)
    renderSettings()

    expect(await screen.findByTestId("ai-vision-group-not-allowed")).toBeInTheDocument()
    expect(screen.queryByTestId("ai-vision-mode")).not.toBeInTheDocument()
    expect(screen.queryByTestId("ai-vision-save")).not.toBeInTheDocument()
  })

  it("shows the AI section to group admins only, and Info for a link to it", async () => {
    const backend = groupBackend("user")
    server.use(...backend.handlers)
    renderSettings()

    await waitFor(() =>
      expect(screen.getByTestId("group-settings-nav-info")).toHaveAttribute("data-active", "true")
    )
    expect(screen.queryByTestId("group-settings-nav-ai")).not.toBeInTheDocument()
    expect(screen.queryByTestId("group-section-ai")).not.toBeInTheDocument()
    expect(
      screen.queryByRole("switch", { name: "Scan documents from other systems" })
    ).not.toBeInTheDocument()
  })
})
