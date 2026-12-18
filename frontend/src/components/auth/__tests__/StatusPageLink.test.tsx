import { beforeEach, describe, expect, it } from "vitest"
import { http as msw, HttpResponse } from "msw"
import { screen, waitFor } from "@testing-library/react"
import { axe } from "jest-axe"

import { AuthLayout } from "@/components/auth/AuthLayout"
import { featureFlagsKeys } from "@/features/feature-flags/keys"
import { __resetHttpForTests } from "@/lib/http"
import { featureFlagHandlers } from "@/test/handlers"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"

const api = (path: string) => `${window.location.origin}/api/v1${path}`

// The "Service status" link (#2150) sits under every screen that uses
// AuthLayout, and only when the deployment serves a status page address.
function renderLayout() {
  return renderWithProviders({
    children: (
      <AuthLayout>
        <div data-testid="auth-child">form</div>
      </AuthLayout>
    ),
  })
}

// Waits until the boot fetch of the deployment flags has settled, so an
// absent link is not just a link that has not loaded yet.
async function flagsSettled(
  queryClient: ReturnType<typeof renderLayout>["queryClient"],
  status: "success" | "error"
) {
  await waitFor(() => {
    expect(queryClient.getQueryState(featureFlagsKeys.all)?.status).toBe(status)
  })
}

beforeEach(() => {
  __resetHttpForTests()
})

describe("<StatusPageLink /> in AuthLayout", () => {
  it("links to the status page in a new tab when the deployment sets one", async () => {
    server.use(...featureFlagHandlers.set({ status_page_url: "https://status.example.com/inv" }))
    const { container } = renderLayout()

    const link = await screen.findByRole("link", {
      name: "Service status (opens in a new tab)",
    })
    expect(link).toHaveAttribute("href", "https://status.example.com/inv")
    expect(link).toHaveAttribute("target", "_blank")
    expect(link).toHaveAttribute("rel", "noopener noreferrer")
    expect(screen.getByTestId("auth-child")).toBeInTheDocument()
    expect(await axe(container)).toHaveNoViolations()
  })

  it("shows no link when the deployment sets no status page", async () => {
    const { queryClient } = renderLayout()
    await flagsSettled(queryClient, "success")
    expect(screen.queryByTestId("auth-status-page-link")).not.toBeInTheDocument()
  })

  it("shows no link when the flags cannot be loaded", async () => {
    server.use(msw.get(api("/feature-flags"), () => new HttpResponse(null, { status: 500 })))
    const { queryClient } = renderLayout()
    await flagsSettled(queryClient, "error")
    expect(screen.queryByTestId("auth-status-page-link")).not.toBeInTheDocument()
  })

  it("shows no link for an address that is not http or https", async () => {
    server.use(...featureFlagHandlers.set({ status_page_url: "javascript:alert(1)" }))
    const { queryClient } = renderLayout()
    await flagsSettled(queryClient, "success")
    expect(screen.queryByTestId("auth-status-page-link")).not.toBeInTheDocument()
  })
})
