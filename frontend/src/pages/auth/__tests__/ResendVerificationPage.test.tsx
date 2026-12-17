import { beforeEach, describe, expect, it } from "vitest"
import { http as msw, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { screen, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { ResendVerificationPage } from "@/pages/auth/ResendVerificationPage"
import { AuthProvider } from "@/features/auth/AuthContext"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"
import { clearAuth } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"

const api = (path: string) => `${window.location.origin}/api/v1${path}`

// The server's answer, the same for every address (handleResendVerification).
const neutralAnswer = {
  message: "If the email exists and is unverified, a new verification link has been sent.",
}

function renderPage(state?: unknown) {
  return renderWithProviders({
    initialEntries: [{ pathname: "/resend-verification", state }],
    routes: (
      <Route
        path="/resend-verification"
        element={
          <AuthProvider>
            <ResendVerificationPage />
          </AuthProvider>
        }
      />
    ),
  })
}

// Records the addresses the page asked a new link for.
function recordRequests(): string[] {
  const sent: string[] = []
  server.use(
    msw.post(api("/resend-verification"), async ({ request }) => {
      sent.push(((await request.json()) as { email: string }).email)
      return HttpResponse.json(neutralAnswer)
    })
  )
  return sent
}

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
})

describe("<ResendVerificationPage />", () => {
  it("asks for the address and sends nothing without one", async () => {
    const sent = recordRequests()
    const user = userEvent.setup()
    renderPage()

    expect(screen.getByRole("heading", { name: "Get a new verification link" })).toBeVisible()
    expect(screen.getByTestId("email")).toHaveValue("")
    await user.click(screen.getByTestId("submit-button"))

    expect(await screen.findByTestId("email-error")).toBeInTheDocument()

    await user.type(screen.getByTestId("email"), "   ")
    await user.click(screen.getByTestId("submit-button"))
    expect(await screen.findByTestId("email-error")).toBeInTheDocument()
    expect(screen.queryByTestId("resend-verification-sent")).not.toBeInTheDocument()
    expect(sent).toEqual([])
  })

  it("shows the same neutral confirmation for every address", async () => {
    const sent = recordRequests()
    const user = userEvent.setup()
    const confirmations: string[] = []
    for (const email of ["waiting@example.com", "nobody@example.com"]) {
      const { unmount } = renderPage()
      await user.type(screen.getByTestId("email"), `  ${email} `)
      await user.click(screen.getByTestId("submit-button"))
      const confirmation = await screen.findByTestId("resend-verification-sent")
      expect(within(confirmation).getByText(email)).toBeInTheDocument()
      confirmations.push((confirmation.textContent ?? "").replace(email, "<email>"))
      unmount()
    }

    expect(sent).toEqual(["waiting@example.com", "nobody@example.com"])
    expect(confirmations[0]).toBe(confirmations[1])
    expect(confirmations[0]).toContain(
      "If an account with the address <email> waits for its confirmation, we sent a new link to it."
    )
  })

  it("fills in the address the sign-in page passes", async () => {
    const sent = recordRequests()
    const user = userEvent.setup()
    renderPage({ email: "refused@example.com" })

    expect(screen.getByTestId("email")).toHaveValue("refused@example.com")
    await user.click(screen.getByTestId("submit-button"))
    await screen.findByTestId("resend-verification-sent")
    expect(sent).toEqual(["refused@example.com"])
  })

  it("sends the link again from the confirmation", async () => {
    const sent = recordRequests()
    const user = userEvent.setup()
    renderPage({ email: "waiting@example.com" })
    await user.click(screen.getByTestId("submit-button"))
    await user.click(await screen.findByTestId("resend-verification-again"))

    await expect.poll(() => sent).toEqual(["waiting@example.com", "waiting@example.com"])
    expect(screen.getByTestId("resend-verification-sent")).toBeInTheDocument()
  })

  it("shows the rate-limit message on 429 and stays on the form", async () => {
    server.use(
      msw.post(
        api("/resend-verification"),
        () =>
          new HttpResponse("Rate limit exceeded. Please try again later.", {
            status: 429,
            headers: { "Retry-After": "3600" },
          })
      )
    )
    const user = userEvent.setup()
    renderPage({ email: "waiting@example.com" })
    await user.click(screen.getByTestId("submit-button"))

    expect(await screen.findByTestId("server-error")).toHaveTextContent(
      "Too many requests from your network. Try again in an hour."
    )
    expect(screen.queryByTestId("resend-verification-sent")).not.toBeInTheDocument()
  })

  it("shows the rate-limit message when sending again is refused", async () => {
    let calls = 0
    server.use(
      msw.post(api("/resend-verification"), () => {
        calls++
        return calls === 1
          ? HttpResponse.json(neutralAnswer)
          : new HttpResponse("Rate limit exceeded. Please try again later.", { status: 429 })
      })
    )
    const user = userEvent.setup()
    renderPage({ email: "waiting@example.com" })
    await user.click(screen.getByTestId("submit-button"))
    await user.click(await screen.findByTestId("resend-verification-again"))

    expect(await screen.findByTestId("resend-error")).toHaveTextContent(
      "Too many requests from your network."
    )
  })

  it("shows a translated message, not the server's text, for other failures", async () => {
    server.use(
      msw.post(
        api("/resend-verification"),
        () => new HttpResponse("Internal server error", { status: 500 })
      )
    )
    const user = userEvent.setup()
    renderPage({ email: "waiting@example.com" })
    await user.click(screen.getByTestId("submit-button"))

    expect(await screen.findByTestId("server-error")).toHaveTextContent(
      "Could not send the link. Please try again."
    )
  })
})
