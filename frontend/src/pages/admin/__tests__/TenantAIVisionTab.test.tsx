import { screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { http, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { beforeAll, beforeEach, describe, expect, it } from "vitest"

import { AuthProvider } from "@/features/auth/AuthContext"
import { BackofficeAuthProvider } from "@/features/backoffice/auth/context"
import { clearBackofficeAuth, setBackofficeAccessToken } from "@/features/backoffice/auth/storage"
import { initI18n } from "@/i18n"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { TenantAIVisionTab } from "@/pages/admin/TenantAIVisionTab"
import { backofficeAuthHandlers } from "@/test/handlers"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"

const api = (path: string) => `${window.location.origin}/api/v1${path}`

const serverProvider = { kind: "anthropic", model: "claude-sonnet-4-6" }

beforeAll(async () => {
  await initI18n({ lng: "en" })
})

beforeEach(() => {
  clearAuth()
  clearBackofficeAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
  setAccessToken("good-token")
  setBackofficeAccessToken("good-bo-token")
  server.use(...backofficeAuthHandlers.signedIn())
})

function renderTab(canManage = true) {
  return renderWithProviders({
    initialPath: "/admin/tenants/t1",
    routes: (
      <Route
        path="/admin/tenants/:tenantId"
        element={
          <AuthProvider>
            <BackofficeAuthProvider>
              <TenantAIVisionTab tenantId="t1" canManage={canManage} />
            </BackofficeAuthProvider>
          </AuthProvider>
        }
      />
    ),
  })
}

// seed answers the settings GET. Without a mode, it is what the server
// derives: custom with providers, inherit without.
function seed(data: { providers: unknown[]; mode?: string } & Record<string, unknown>) {
  const mode = data.mode ?? (data.providers.length > 0 ? "custom" : "inherit")
  server.use(
    http.get(api("/admin/tenants/t1/ai-vision"), () =>
      HttpResponse.json({ data: { ...data, mode } })
    )
  )
}

describe("TenantAIVisionTab", () => {
  it("says the tenant uses the server's provider when it has none of its own", async () => {
    seed({
      source: "server",
      providers: [],
      server: serverProvider,
      tenant_providers_allowed: true,
    })
    renderTab()
    const summary = await screen.findByTestId("ai-vision-source-server")
    expect(summary).toHaveTextContent("anthropic (claude-sonnet-4-6)")
    // Inherit mode: no provider editor, the server's provider applies.
    expect(screen.getByLabelText(/Use the server's provider/)).toBeChecked()
    expect(screen.queryByTestId("ai-vision-add-provider")).not.toBeInTheDocument()
  })

  it("says AI scanning is off when neither the tenant nor the server has a provider", async () => {
    seed({ source: "none", providers: [], server: null, tenant_providers_allowed: true })
    renderTab()
    expect(await screen.findByTestId("ai-vision-source-none")).toHaveTextContent(
      "No AI provider is available for this tenant"
    )
  })

  it("lists the tenant's providers in order without their keys", async () => {
    seed({
      source: "tenant",
      providers: [
        {
          id: "p1",
          kind: "anthropic",
          model: "claude-sonnet-5-5",
          base_url: "",
          api_key_set: true,
          api_key_hint: "a1b2",
        },
        {
          id: "p2",
          kind: "openai",
          model: "gpt-4o",
          base_url: "",
          api_key_set: true,
          api_key_hint: "c3d4",
        },
      ],
      server: serverProvider,
      tenant_providers_allowed: true,
    })
    renderTab()
    expect(await screen.findByTestId("ai-vision-source-tenant")).toHaveTextContent(
      "This tenant uses its own 2 AI providers"
    )
    const rows = screen.getAllByTestId("ai-vision-provider-row")
    expect(rows).toHaveLength(2)
    expect(within(rows[0]).getByText("Tried first")).toBeInTheDocument()
    expect(within(rows[1]).getByText("Fallback")).toBeInTheDocument()
    expect(within(rows[0]).getByPlaceholderText("Stored key ending in a1b2")).toHaveValue("")
  })

  it("saves a new provider, reordered, and keeps the stored keys", async () => {
    let sent: unknown = null
    seed({
      source: "tenant",
      providers: [
        {
          id: "p1",
          kind: "anthropic",
          model: "claude-sonnet-5-5",
          base_url: "",
          api_key_set: true,
          api_key_hint: "a1b2",
        },
      ],
      server: null,
      tenant_providers_allowed: true,
    })
    server.use(
      http.put(api("/admin/tenants/t1/ai-vision"), async ({ request }) => {
        sent = await request.json()
        return HttpResponse.json({
          data: {
            revision: 1,
            mode: "custom",
            source: "tenant",
            providers: [
              {
                id: "p2",
                kind: "openai",
                model: "gpt-4o",
                base_url: "",
                api_key_set: true,
                api_key_hint: "9999",
              },
              {
                id: "p1",
                kind: "anthropic",
                model: "claude-sonnet-5-5",
                base_url: "",
                api_key_set: true,
                api_key_hint: "a1b2",
              },
            ],
            server: null,
            tenant_providers_allowed: true,
          },
        })
      })
    )
    const user = userEvent.setup()
    renderTab()
    await screen.findByTestId("ai-vision-source-tenant")

    await user.click(screen.getByTestId("ai-vision-add-provider"))
    const rows = screen.getAllByTestId("ai-vision-provider-row")
    const added = rows[1]
    expect(within(added).getByText("Enter an API key.")).toBeInTheDocument()
    expect(screen.getByTestId("ai-vision-save")).toBeDisabled()

    await user.clear(within(added).getByLabelText("Model"))
    await user.type(within(added).getByLabelText("Model"), "gpt-4o")
    await user.type(within(added).getByLabelText("API key"), "sk-openai-9999")
    await user.click(within(added).getByRole("button", { name: "Move up" }))
    await user.click(screen.getByTestId("ai-vision-save"))

    await waitFor(() => expect(sent).not.toBeNull())
    expect(sent).toEqual({
      revision: 0,
      mode: "custom",
      groups_allowed: false,
      providers: [
        { kind: "anthropic", model: "gpt-4o", base_url: "", effort: "", api_key: "sk-openai-9999" },
        {
          id: "p1",
          kind: "anthropic",
          model: "claude-sonnet-5-5",
          base_url: "",
          effort: "",
          api_key: "",
        },
      ],
    })
    await waitFor(() => expect(screen.getAllByTestId("ai-vision-provider-row")).toHaveLength(2))
  })

  it("reports a failed provider test", async () => {
    seed({
      source: "tenant",
      providers: [
        {
          id: "p1",
          kind: "anthropic",
          model: "claude-sonnet-5-5",
          base_url: "",
          api_key_set: true,
          api_key_hint: "a1b2",
        },
      ],
      server: null,
      tenant_providers_allowed: true,
    })
    server.use(
      http.post(api("/admin/tenants/t1/ai-vision/test"), () =>
        HttpResponse.json({ data: { ok: false, error: "auth" } })
      )
    )
    const user = userEvent.setup()
    renderTab()
    await screen.findByTestId("ai-vision-source-tenant")
    await user.click(screen.getByRole("button", { name: "Test" }))
    expect(await screen.findByTestId("ai-vision-test-failed")).toHaveTextContent(
      "The provider refused the API key."
    )
  })

  it("is read-only for an operator who cannot manage tenants", async () => {
    seed({
      source: "server",
      providers: [],
      server: serverProvider,
      tenant_providers_allowed: true,
    })
    renderTab(false)
    await screen.findByTestId("ai-vision-source-server")
    expect(screen.queryByTestId("ai-vision-add-provider")).not.toBeInTheDocument()
    expect(screen.queryByTestId("ai-vision-save")).not.toBeInTheDocument()
  })

  it("says so when the server does not let tenants set providers", async () => {
    seed({
      source: "server",
      providers: [],
      server: serverProvider,
      tenant_providers_allowed: false,
    })
    renderTab()
    expect(await screen.findByTestId("ai-vision-tenant-providers-off")).toBeInTheDocument()
    expect(screen.queryByTestId("ai-vision-add-provider")).not.toBeInTheDocument()
  })

  it("asks for the key again when a stored provider moves to another endpoint", async () => {
    seed({
      source: "tenant",
      providers: [
        {
          id: "p1",
          kind: "anthropic",
          model: "claude-sonnet-5-5",
          base_url: "",
          api_key_set: true,
          api_key_hint: "a1b2",
        },
      ],
      server: null,
      tenant_providers_allowed: true,
    })
    const user = userEvent.setup()
    renderTab()
    await screen.findByTestId("ai-vision-source-tenant")
    const row = screen.getByTestId("ai-vision-provider-row")
    await user.type(within(row).getByLabelText("Endpoint (optional)"), "https://llm.example.com")
    expect(
      within(row).getByText("Enter the API key again: the provider or the endpoint changed.")
    ).toBeInTheDocument()
    expect(screen.getByTestId("ai-vision-save")).toBeDisabled()
    await user.type(within(row).getByLabelText("API key"), "sk-new-key-5678")
    expect(screen.getByTestId("ai-vision-save")).toBeEnabled()
  })

  it("offers the models the provider lists", async () => {
    let sent: unknown = null
    seed({
      source: "tenant",
      providers: [
        {
          id: "p1",
          kind: "anthropic",
          model: "claude-sonnet-5-5",
          base_url: "",
          api_key_set: true,
          api_key_hint: "a1b2",
        },
      ],
      server: null,
      tenant_providers_allowed: true,
    })
    server.use(
      http.post(api("/admin/tenants/t1/ai-vision/models"), async ({ request }) => {
        sent = await request.json()
        return HttpResponse.json({
          data: { models: [{ id: "claude-haiku-5-5" }, { id: "claude-sonnet-5-5" }] },
        })
      })
    )
    const user = userEvent.setup()
    renderTab()
    await screen.findByTestId("ai-vision-source-tenant")
    await user.click(screen.getByTestId("ai-vision-load-models"))
    expect(await screen.findByTestId("ai-vision-models-loaded")).toHaveTextContent(
      "2 models offered"
    )
    expect(sent).toEqual({
      provider: {
        id: "p1",
        kind: "anthropic",
        model: "claude-sonnet-5-5",
        base_url: "",
        effort: "",
        api_key: "",
      },
    })
    // The field holds a listed model, so the whole list is offered.
    const field = screen.getByLabelText("Model")
    await user.click(field)
    const list = await screen.findByTestId("ai-vision-model-suggestions")
    expect(
      within(list)
        .getAllByRole("option")
        .map((o) => o.textContent)
    ).toEqual(["claude-haiku-5-5", "claude-sonnet-5-5"])
    // Typing narrows the list, and the arrow keys and Enter pick a model.
    await user.clear(field)
    await user.type(field, "haiku")
    expect(
      within(screen.getByTestId("ai-vision-model-suggestions"))
        .getAllByRole("option")
        .map((o) => o.textContent)
    ).toEqual(["claude-haiku-5-5"])
    await user.keyboard("{ArrowDown}{Enter}")
    expect(field).toHaveValue("claude-haiku-5-5")
  })

  it("keeps password managers away from the provider form", async () => {
    seed({
      source: "tenant",
      providers: [
        {
          id: "p1",
          kind: "anthropic",
          model: "claude-sonnet-5-5",
          base_url: "",
          api_key_set: true,
          api_key_hint: "a1b2",
        },
      ],
      server: null,
      tenant_providers_allowed: true,
    })
    const { container } = renderTab()
    await screen.findByTestId("ai-vision-source-tenant")
    expect(container.querySelector('input[type="password"]')).toBeNull()
    expect(container.querySelector("datalist")).toBeNull()
    expect(screen.getByLabelText("API key")).toHaveAttribute("autocomplete", "off")
    expect(screen.getByLabelText("Model")).toHaveAttribute("autocomplete", "off")
  })

  it("refuses to save over settings someone else saved", async () => {
    seed({
      revision: 3,
      source: "server",
      providers: [],
      server: serverProvider,
      tenant_providers_allowed: true,
    })
    let sentRevision: unknown = null
    server.use(
      http.put(api("/admin/tenants/t1/ai-vision"), async ({ request }) => {
        sentRevision = ((await request.json()) as { revision: number }).revision
        return HttpResponse.json(
          { errors: [{ status: "Conflict", code: "admin.tenant.ai_vision_conflict" }] },
          { status: 409 }
        )
      })
    )
    const user = userEvent.setup()
    renderTab()
    await screen.findByTestId("ai-vision-source-server")
    await user.click(screen.getByLabelText(/Use this tenant's own providers/))
    await user.click(screen.getByTestId("ai-vision-add-provider"))
    const row = screen.getByTestId("ai-vision-provider-row")
    await user.type(within(row).getByLabelText("API key"), "sk-ant-new-key-1234")
    await user.click(screen.getByTestId("ai-vision-save"))

    expect(await screen.findByTestId("ai-vision-stored-changed")).toBeInTheDocument()
    expect(sentRevision).toBe(3)
    // The edit is kept.
    expect(
      within(screen.getByTestId("ai-vision-provider-row")).getByLabelText("API key")
    ).toHaveValue("sk-ant-new-key-1234")
  })

  it("turns AI scanning off for the tenant", async () => {
    let sent: unknown = null
    seed({
      revision: 2,
      source: "server",
      providers: [],
      server: serverProvider,
      tenant_providers_allowed: true,
    })
    server.use(
      http.put(api("/admin/tenants/t1/ai-vision"), async ({ request }) => {
        sent = await request.json()
        return HttpResponse.json({
          data: {
            revision: 3,
            mode: "off",
            source: "off",
            providers: [],
            server: serverProvider,
            tenant_providers_allowed: true,
          },
        })
      })
    )
    const user = userEvent.setup()
    renderTab()
    await screen.findByTestId("ai-vision-source-server")
    await user.click(screen.getByLabelText(/^Off/))
    await user.click(screen.getByTestId("ai-vision-save"))
    await waitFor(() =>
      expect(sent).toEqual({ revision: 2, mode: "off", providers: [], groups_allowed: false })
    )
    expect(await screen.findByTestId("ai-vision-source-off")).toBeInTheDocument()
  })

  it("does not save a mode change over a provider entry with a problem", async () => {
    seed({
      source: "tenant",
      providers: [
        {
          id: "p1",
          kind: "anthropic",
          model: "claude-sonnet-5-5",
          base_url: "",
          api_key_set: true,
          api_key_hint: "a1b2",
        },
      ],
      server: serverProvider,
      tenant_providers_allowed: true,
    })
    const user = userEvent.setup()
    renderTab()
    await screen.findByTestId("ai-vision-source-tenant")
    await user.click(screen.getByTestId("ai-vision-add-provider"))
    await user.click(screen.getByLabelText(/^Off/))
    expect(screen.getByTestId("ai-vision-hidden-row-problem")).toBeInTheDocument()
    expect(screen.getByTestId("ai-vision-save")).toBeDisabled()
  })

  it("lets the platform admin allow the tenant's groups their own providers", async () => {
    seed({
      revision: 3,
      source: "server",
      providers: [],
      server: serverProvider,
      tenant_providers_allowed: true,
      groups_allowed: false,
    })
    let sent: unknown = null
    server.use(
      http.put(api("/admin/tenants/t1/ai-vision"), async ({ request }) => {
        sent = await request.json()
        return HttpResponse.json({
          data: {
            revision: 4,
            mode: "inherit",
            source: "server",
            providers: [],
            server: serverProvider,
            tenant_providers_allowed: true,
            groups_allowed: true,
          },
        })
      })
    )
    const user = userEvent.setup()
    renderTab()
    const toggle = await screen.findByTestId("ai-vision-groups-allowed")
    expect(toggle).not.toBeChecked()
    await user.click(toggle)
    await user.click(screen.getByTestId("ai-vision-save"))
    await waitFor(() =>
      expect(sent).toEqual({ revision: 3, mode: "inherit", providers: [], groups_allowed: true })
    )
    await waitFor(() => expect(screen.getByTestId("ai-vision-groups-allowed")).toBeChecked())
  })
})
