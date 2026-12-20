import { beforeEach, describe, expect, it, vi } from "vitest"
import { http as msw, HttpResponse } from "msw"
import { screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { Route } from "react-router-dom"

import { DocumentDeliverySetup } from "@/components/groups/DocumentDeliverySetup"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { GroupSettingsPage } from "@/pages/groups/GroupSettingsPage"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"

const api = (path: string) => `${window.location.origin}/api/v1${path}`
const group = { id: "g1", slug: "household", name: "Household", group_currency: "USD" }
const secret = "inv_pat_synthetic_delivery_value_for_tests"

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
  setAccessToken("good-token")
})

function installBackend(role: "user" | "viewer", mfa: "none" | "active" = "none") {
  const create = vi.fn()
  server.use(
    msw.get(api("/auth/me"), () =>
      HttpResponse.json({ id: "u1", name: "Alex", has_password: true })
    ),
    msw.get(api("/auth/mfa/status"), () =>
      HttpResponse.json({ state: mfa, backup_codes_remaining: 2 })
    ),
    msw.get(api("/groups"), () =>
      HttpResponse.json({ data: [{ id: group.id, type: "groups", attributes: group }] })
    ),
    msw.get(api("/groups/g1"), () =>
      HttpResponse.json({ data: { id: group.id, type: "groups", attributes: group } })
    ),
    msw.get(api("/g/household/plan"), () =>
      HttpResponse.json({
        plan: {
          id: "unlimited",
          name: "Unlimited",
          max_items: null,
          max_locations: null,
          max_storage_bytes: null,
          allows_restore: true,
          allows_api_access: true,
        },
        usage: { items: 0, locations: 0, storage_bytes: 0 },
      })
    ),
    msw.get(api("/groups/g1/members"), () =>
      HttpResponse.json({
        data: [
          {
            id: "m1",
            type: "memberships",
            attributes: { id: "m1", group_id: group.id, member_user_id: "u1", role },
          },
        ],
      })
    ),
    msw.get(api("/users/me/api-tokens"), () =>
      HttpResponse.json({
        tokens: [
          { id: "t1", group_id: group.id, scope: "intake", name: "This webhook" },
          { id: "t2", group_id: "other", scope: "intake", name: "Other group" },
          { id: "t3", group_id: group.id, scope: "read_only", name: "Other scope" },
        ],
      })
    ),
    msw.post(api("/users/me/api-tokens"), async ({ request }) => {
      const body = await request.json()
      create(body)
      return HttpResponse.json({ token: { id: "t4", name: "Paperless-ngx, Household" }, secret })
    })
  )
  return create
}

function renderSettings() {
  return renderWithProviders({
    withAuth: true,
    withGroup: true,
    initialPath: "/groups/g1/settings?section=documents",
    routes: (
      <Route
        path="/groups/:groupId/settings"
        element={
          <ConfirmProvider>
            <GroupSettingsPage />
          </ConfirmProvider>
        }
      />
    ),
  })
}

describe("Document delivery setup", () => {
  it("shows a group's delivery activity to members who can add items", async () => {
    installBackend("user")
    renderSettings()
    expect(await screen.findByText("This webhook")).toBeInTheDocument()
    expect(screen.getByText("Never used")).toBeInTheDocument()
    expect(screen.queryByText("Other group")).not.toBeInTheDocument()
    expect(screen.queryByText("Other scope")).not.toBeInTheDocument()
  })

  it("hides the section for a viewer opening its URL", async () => {
    installBackend("viewer")
    renderSettings()
    await waitFor(() =>
      expect(screen.getByTestId("group-settings-nav-info")).toHaveAttribute("data-active", "true")
    )
    expect(screen.queryByTestId("group-settings-nav-documents")).not.toBeInTheDocument()
    expect(screen.queryByTestId("group-section-document-delivery")).not.toBeInTheDocument()
  })

  it.each(["none", "active"] as const)("creates a fixed group token with %s MFA", async (mfa) => {
    const create = installBackend("user", mfa)
    const user = userEvent.setup()
    const { queryClient } = renderSettings()
    await user.click(await screen.findByRole("button", { name: "Create delivery token" }))
    const dialog = within(await screen.findByRole("dialog"))
    expect(dialog.getByTestId("api-token-name")).toHaveValue("Paperless-ngx, Household")
    expect(dialog.getByLabelText("Access")).toHaveValue("Deliver documents only")
    expect(dialog.getByLabelText("Group")).toHaveValue("Household")
    await user.type(await dialog.findByTestId("api-token-password"), "test-password")
    if (mfa === "active") {
      await user.type(await dialog.findByTestId("api-token-code"), "123456")
    }
    await user.click(dialog.getByTestId("api-token-create-submit"))
    expect(await screen.findByTestId("api-token-secret")).toHaveValue(`Bearer ${secret}`)
    expect(create).toHaveBeenCalledWith(
      expect.objectContaining({
        scope: "intake",
        group_id: group.id,
        current_password: "test-password",
        ...(mfa === "active" ? { totp_code: "123456" } : {}),
      })
    )
    await user.click(screen.getByTestId("api-token-reveal-done"))
    await waitFor(() => expect(screen.queryByTestId("api-token-secret")).not.toBeInTheDocument())
    await waitFor(() => expect(queryClient.getMutationCache().getAll()).toHaveLength(0))
    expect(screen.getByRole("textbox", { name: "Authorization header value" })).toHaveValue(
      "Bearer <token>"
    )
  })

  it("copies the group URL and only includes a source instance when set", async () => {
    installBackend("user")
    const user = userEvent.setup()
    renderWithProviders({
      withAuth: true,
      withGroup: true,
      children: (
        <DocumentDeliverySetup
          groupId={group.id}
          groupName={group.name}
          groupSlug="home inventory"
          origin="https://inventory.example"
        />
      ),
    })
    await user.click(screen.getByRole("button", { name: "Copy Webhook URL" }))
    expect(await navigator.clipboard.readText()).toBe(
      "https://inventory.example/api/v1/g/home%20inventory/intake"
    )
    const table = within(screen.getByRole("table", { name: "Webhook params" }))
    expect(table.queryByText("source_instance")).not.toBeInTheDocument()
    await user.type(screen.getByLabelText("Source instance (optional)"), "home")
    expect(table.getByText("source_instance")).toBeInTheDocument()
    expect(table.getByText("home")).toBeInTheDocument()
  })

  it("warns when the copied URL points to localhost", () => {
    installBackend("user")
    renderWithProviders({
      withAuth: true,
      withGroup: true,
      children: (
        <DocumentDeliverySetup
          groupId={group.id}
          groupName={group.name}
          groupSlug={group.slug}
          origin="http://127.0.0.1:3333"
        />
      ),
    })
    expect(
      screen.getByText(/Use an Inventario address that Paperless-ngx can reach/)
    ).toBeInTheDocument()
  })

  it("keeps the reveal reachable while creating a token for a long group name", async () => {
    installBackend("user")
    let respond = () => {}
    const pending = new Promise<void>((resolve) => {
      respond = resolve
    })
    server.use(
      msw.post(api("/users/me/api-tokens"), async () => {
        await pending
        return HttpResponse.json({ token: { id: "t5", name: "Paperless-ngx" }, secret })
      })
    )
    const user = userEvent.setup()
    renderWithProviders({
      withAuth: true,
      withGroup: true,
      children: (
        <DocumentDeliverySetup
          groupId={group.id}
          groupName={"🏠".repeat(100)}
          groupSlug={group.slug}
        />
      ),
    })
    await user.click(await screen.findByRole("button", { name: "Create delivery token" }))
    const dialog = within(await screen.findByRole("dialog"))
    const name = dialog.getByTestId<HTMLInputElement>("api-token-name").value
    expect(Array.from(name)).toHaveLength(100)
    await user.type(await dialog.findByTestId("api-token-password"), "test-password")
    const submit = dialog.getByTestId("api-token-create-submit")
    try {
      await user.click(submit)
      await waitFor(() => expect(submit).toBeDisabled())
      await user.keyboard("{Escape}")
      expect(submit).toBeInTheDocument()
    } finally {
      respond()
    }
    expect(await screen.findByTestId("api-token-secret")).toHaveValue(`Bearer ${secret}`)
  })
})
