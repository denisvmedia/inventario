import { beforeEach, describe, expect, it } from "vitest"
import { http as msw, HttpResponse } from "msw"
import { Route, useLocation } from "react-router-dom"
import { screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { NoGroupPage } from "@/pages/NoGroupPage"
import { AuthProvider } from "@/features/auth/AuthContext"
import { GroupProvider } from "@/features/group/GroupContext"
import { capture } from "@/test/capture"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"

const api = (path: string) => `${window.location.origin}/api/v1${path}`

function LocationProbe() {
  const loc = useLocation()
  return <div data-testid="loc" data-pathname={loc.pathname} />
}

function renderNoGroup() {
  setAccessToken("good-token")
  return renderWithProviders({
    initialPath: "/no-group",
    routes: (
      <>
        <Route
          path="/no-group"
          element={
            <AuthProvider>
              <GroupProvider>
                <NoGroupPage />
              </GroupProvider>
            </AuthProvider>
          }
        />
        <Route path="*" element={<LocationProbe />} />
      </>
    ),
  })
}

const baseHandlers = [
  msw.get(api("/auth/me"), () =>
    HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
  ),
  msw.get(api("/currencies"), () => HttpResponse.json(["USD", "CZK"])),
  msw.get(api("/groups"), () => HttpResponse.json({ data: [] })),
]

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
})

describe("<NoGroupPage />", () => {
  it("renders the welcome copy and the create-group CTA", async () => {
    server.use(...baseHandlers)
    renderNoGroup()
    expect(await screen.findByTestId("no-group-view")).toBeInTheDocument()
    expect(screen.getByTestId("no-group-create-button")).toBeInTheDocument()
    // The inline form is collapsed until the user clicks the CTA.
    expect(screen.queryByTestId("no-group-name-input")).not.toBeInTheDocument()
  })

  // #3296: a new user has no figures, and example numbers read as theirs.
  // The page shows none, makes no claim about typical inventories, and
  // says how to join with an invitation instead.
  it("shows no figures before the first group exists (#3296)", async () => {
    server.use(...baseHandlers)
    renderNoGroup()
    const view = await screen.findByTestId("no-group-view")
    expect(screen.queryByTestId("no-group-teaser")).not.toBeInTheDocument()
    expect(view.textContent).not.toMatch(/\d/)
    expect(view).not.toHaveTextContent(/most users/i)
    expect(view).not.toHaveTextContent("→")
  })

  it("explains how to join with an invitation, after the create action", async () => {
    server.use(...baseHandlers)
    renderNoGroup()
    const invite = await screen.findByTestId("no-group-invite")
    expect(invite).toHaveTextContent("or join with an invitation")
    expect(invite).toHaveTextContent("Open the invitation link")
    // Nothing in the block looks like a link it is not.
    expect(invite.querySelector("a, button")).toBeNull()
    const cta = screen.getByTestId("no-group-create-button")
    expect(cta.compareDocumentPosition(invite) & Node.DOCUMENT_POSITION_FOLLOWING).not.toBe(0)
    // The arrow in the button is decoration; the name is the label alone.
    expect(screen.getByRole("button", { name: "Create group" })).toBe(cta)
  })

  it("clicking the CTA reveals the inline create-group form", async () => {
    server.use(...baseHandlers)
    const user = userEvent.setup()
    renderNoGroup()
    await user.click(await screen.findByTestId("no-group-create-button"))
    expect(await screen.findByTestId("no-group-name-input")).toBeInTheDocument()
    expect(screen.getByTestId("no-group-submit")).toBeInTheDocument()
  })

  it("caps the group name at 100 characters, counted as the server counts (#2919)", async () => {
    server.use(...baseHandlers)
    const user = userEvent.setup()
    renderNoGroup()
    await user.click(await screen.findByTestId("no-group-create-button"))
    const input = await screen.findByTestId("no-group-name-input")
    await user.click(input)
    // One emoji is two UTF-16 units; the server allows 100 of them.
    await user.paste("🏠".repeat(120))
    expect(input).toHaveValue("🏠".repeat(100))
  })

  it("creates the first group in CZK with the Collection preset and opens it directly", async () => {
    const captured = capture<{ data?: { attributes?: { name?: string } } }>()
    server.use(
      ...baseHandlers,
      msw.post(api("/groups"), async ({ request }) => {
        captured.value = (await request.json()) as typeof captured.value
        const name = captured.value?.data?.attributes?.name ?? ""
        return HttpResponse.json(
          {
            data: {
              id: "g-new",
              type: "groups",
              attributes: {
                id: "g-new",
                slug: "household",
                name,
                group_currency: "CZK",
                icon: "",
              },
            },
          },
          { status: 201 }
        )
      })
    )
    const user = userEvent.setup()
    renderNoGroup()
    await user.click(await screen.findByTestId("no-group-create-button"))
    await user.type(await screen.findByTestId("no-group-name-input"), "Household")
    const currency = screen.getByRole("combobox", { name: /group currency/i })
    expect(currency).toHaveTextContent("USD")
    expect(currency).toHaveAccessibleDescription(/currency migration/)
    expect(screen.getByTestId("group-kind-household")).toBeChecked()
    await user.click(currency)
    await user.click(await screen.findByRole("option", { name: /^CZK/ }))
    await user.click(screen.getByTestId("group-kind-collection"))
    await user.click(screen.getByTestId("no-group-submit"))
    // Direct nav to /g/<slug> bypasses the navigate("/") → RootRedirect
    // bounce that raced firefox + webkit (see NoGroupPage comment); the
    // dashboard route is what the e2e suite (no-group-redirect.spec.ts)
    // watches for, so the unit test pins the same contract.
    await waitFor(() =>
      expect(screen.getByTestId("loc").getAttribute("data-pathname")).toBe("/g/household")
    )
    expect(captured.value?.data?.attributes).toMatchObject({
      name: "Household",
      group_currency: "CZK",
      collection_set: true,
      hidden_sections: ["warranties"],
    })
  })

  it("surfaces an inline server error on POST failure", async () => {
    server.use(
      ...baseHandlers,
      msw.post(api("/groups"), () =>
        HttpResponse.json({ errors: [{ detail: "Database is down" }] }, { status: 500 })
      )
    )
    const user = userEvent.setup()
    renderNoGroup()
    await user.click(await screen.findByTestId("no-group-create-button"))
    await user.type(await screen.findByTestId("no-group-name-input"), "Household")
    await user.click(screen.getByTestId("no-group-submit"))
    expect(await screen.findByTestId("no-group-server-error")).toBeInTheDocument()
  })

  it("treats a slug-less 201 as an error and keeps the inline form mounted (#1886)", async () => {
    // BE invariant: every persisted group has a slug. A 201 without one
    // is treated as an error path so the user keeps the form open with
    // feedback instead of seeing a success toast + a stuck page; the
    // earlier `navigate("/")` fallback hid the real symptom via the
    // RootRedirect race.
    server.use(
      ...baseHandlers,
      msw.post(api("/groups"), () =>
        HttpResponse.json(
          {
            data: {
              id: "g-new",
              type: "groups",
              attributes: {
                id: "g-new",
                name: "Household",
                group_currency: "USD",
                icon: "",
              },
            },
          },
          { status: 201 }
        )
      )
    )
    const user = userEvent.setup()
    renderNoGroup()
    await user.click(await screen.findByTestId("no-group-create-button"))
    await user.type(await screen.findByTestId("no-group-name-input"), "Household")
    await user.click(screen.getByTestId("no-group-submit"))
    expect(await screen.findByTestId("no-group-server-error")).toBeInTheDocument()
    // The page must not have navigated. <LocationProbe> only renders
    // when the wildcard route catches a different pathname; it being
    // absent is the assertion that we stayed at /no-group.
    expect(screen.queryByTestId("loc")).not.toBeInTheDocument()
  })

  it("the cancel button collapses the form back to the CTA", async () => {
    server.use(...baseHandlers)
    const user = userEvent.setup()
    renderNoGroup()
    await user.click(await screen.findByTestId("no-group-create-button"))
    expect(await screen.findByTestId("no-group-name-input")).toBeInTheDocument()
    await user.click(screen.getByRole("button", { name: /cancel/i }))
    expect(screen.queryByTestId("no-group-name-input")).not.toBeInTheDocument()
    expect(screen.getByTestId("no-group-create-button")).toBeInTheDocument()
  })

  it("sign-out triggers the logout flow", async () => {
    let logoutCalls = 0
    server.use(
      ...baseHandlers,
      msw.post(api("/auth/logout"), () => {
        logoutCalls++
        return new HttpResponse(null, { status: 204 })
      })
    )
    const user = userEvent.setup()
    renderNoGroup()
    await user.click(await screen.findByTestId("no-group-signout"))
    await waitFor(() => expect(logoutCalls).toBe(1))
  })
})
