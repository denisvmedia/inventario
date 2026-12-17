import { beforeEach, describe, expect, it, onTestFinished } from "vitest"
import { http as msw, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { screen, waitFor, within } from "@testing-library/react"

import { VerifyEmailPage } from "@/pages/auth/VerifyEmailPage"
import { AuthProvider } from "@/features/auth/AuthContext"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"
import { clearAuth } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { i18next } from "@/i18n"
import csAuth from "@/i18n/locales/cs/auth.json"
import enAuth from "@/i18n/locales/en/auth.json"
import ruAuth from "@/i18n/locales/ru/auth.json"

const api = (path: string) => `${window.location.origin}/api/v1${path}`

function renderVerify(path: string) {
  return renderWithProviders({
    initialPath: path,
    routes: (
      <Route
        path="/verify-email"
        element={
          <AuthProvider>
            <VerifyEmailPage />
          </AuthProvider>
        }
      />
    ),
  })
}

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
})

describe("<VerifyEmailPage />", () => {
  it("shows the missing-token state when ?token is absent", () => {
    renderVerify("/verify-email")
    expect(screen.getByTestId("verify-missing")).toBeInTheDocument()
  })

  it("hits /verify-email and renders success on 200", async () => {
    server.use(
      msw.get(api("/verify-email"), ({ request }) => {
        expect(new URL(request.url).searchParams.get("token")).toBe("tok-1")
        return HttpResponse.json({ message: "Email verified!" })
      })
    )
    renderVerify("/verify-email?token=tok-1")
    await waitFor(() => expect(screen.getByTestId("verify-success")).toBeInTheDocument())
    expect(screen.getByTestId("verify-success")).toHaveTextContent(/email verified/i)
  })

  it("renders the expired state when the server says the link expired", async () => {
    server.use(
      msw.get(api("/verify-email"), () =>
        HttpResponse.json("verification link has expired", { status: 410 })
      )
    )
    renderVerify("/verify-email?token=tok-1")
    await waitFor(() => expect(screen.getByTestId("verify-expired")).toBeInTheDocument())
  })

  it("renders the invalid state for any other failure", async () => {
    server.use(
      msw.get(api("/verify-email"), () =>
        HttpResponse.json({ error: "bad token" }, { status: 400 })
      )
    )
    renderVerify("/verify-email?token=tok-1")
    await waitFor(() => expect(screen.getByTestId("verify-invalid")).toBeInTheDocument())
  })
})

// #3343: an expired link, or one a newer link replaced, must not be a dead
// end: both states lead to the page that sends a new link.
describe("VerifyEmailPage — a new link", () => {
  it.each([
    ["expired", "Verification token expired. Please request a new one."],
    ["invalid", "Invalid verification token"],
  ])("offers a new link in the %s state", async (state, body) => {
    server.use(msw.get(api("/verify-email"), () => new HttpResponse(body, { status: 400 })))
    renderVerify("/verify-email?token=tok-1")

    const panel = await screen.findByTestId(`verify-${state}`)
    const link = within(panel).getByRole("link", { name: "Request new link" })
    expect(link).toHaveAttribute("href", "/resend-verification")
    expect(within(panel).getByRole("link", { name: "Back to sign in" })).toHaveAttribute(
      "href",
      "/login"
    )
  })

  it("does not offer one after a successful confirmation", async () => {
    server.use(
      msw.get(api("/verify-email"), () =>
        HttpResponse.json({ message: "Email verified", status: "verified" })
      )
    )
    renderVerify("/verify-email?token=tok-1")

    await screen.findByTestId("verify-success")
    expect(screen.queryByRole("link", { name: "Request new link" })).not.toBeInTheDocument()
  })
})

// #2096: the backend's unknown-token message used to contain the word
// "expired", so every bad token rendered "Link expired". The two cases must
// not collide.
describe("VerifyEmailPage — error classification", () => {
  it("renders 'invalid' for an unknown token", async () => {
    server.use(
      msw.get(api("/verify-email"), () =>
        HttpResponse.json("Invalid verification token", { status: 400 })
      )
    )
    renderVerify("/verify-email?token=nope")

    await waitFor(() => expect(screen.getByTestId("verify-invalid")).toBeInTheDocument())
  })

  it("renders 'expired' for the backend's expiry message", async () => {
    server.use(
      msw.get(api("/verify-email"), () =>
        HttpResponse.json("Verification token expired. Please request a new one.", { status: 400 })
      )
    )
    renderVerify("/verify-email?token=old")

    await waitFor(() => expect(screen.getByTestId("verify-expired")).toBeInTheDocument())
  })
})

// #3291: the server's message is English. The page shows its own copy for
// the status next to it, in the user's language.
describe("VerifyEmailPage — success copy", () => {
  const catalogs = { en: enAuth, cs: csAuth, ru: ruAuth }
  // The bodies GET /verify-email answers, as go/apiserver/registration.go
  // writes them.
  const responses = {
    verified: { message: "Email verified successfully. You can now log in.", status: "verified" },
    verified_inactive: {
      message:
        "Email verified successfully. The account is not active; an administrator has to activate it.",
      status: "verified_inactive",
    },
    already_verified: {
      message: "Email already verified. You can log in now.",
      status: "already_verified",
    },
  } as const

  describe.each(Object.keys(catalogs) as (keyof typeof catalogs)[])("in %s", (lng) => {
    const v = catalogs[lng].verify
    const expected = {
      verified: { title: v.successTitle, body: v.verifiedBody },
      verified_inactive: { title: v.successTitle, body: v.verifiedInactiveBody },
      already_verified: { title: v.alreadyVerifiedTitle, body: v.alreadyVerifiedBody },
    }

    it.each(Object.keys(responses) as (keyof typeof responses)[])(
      "shows the %s outcome and a sign-in action that opens sign-in",
      async (status) => {
        await i18next.changeLanguage(lng)
        onTestFinished(async () => {
          await i18next.changeLanguage("en")
        })
        server.use(msw.get(api("/verify-email"), () => HttpResponse.json(responses[status])))

        renderVerify("/verify-email?token=tok-1")
        const success = await screen.findByTestId("verify-success")
        expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent(expected[status].title)
        expect(success).toHaveTextContent(expected[status].body)
        expect(success).not.toHaveTextContent(responses[status].message)
        const action = screen.getByRole("link", { name: v.signIn })
        expect(action).toHaveAttribute("href", "/login")
      }
    )
  })

  it("falls back to the server's message for a status it does not know", async () => {
    server.use(
      msw.get(api("/verify-email"), () =>
        HttpResponse.json({ message: "Email verified.", status: "something_new" })
      )
    )
    renderVerify("/verify-email?token=tok-1")
    const success = await screen.findByTestId("verify-success")
    expect(success).toHaveTextContent(enAuth.verify.successTitle)
    expect(success).toHaveTextContent("Email verified.")
  })

  it("falls back to the generic copy when the body is empty", async () => {
    server.use(msw.get(api("/verify-email"), () => HttpResponse.json({})))
    renderVerify("/verify-email?token=tok-1")
    const success = await screen.findByTestId("verify-success")
    expect(success).toHaveTextContent(enAuth.verify.successFallback)
  })
})
