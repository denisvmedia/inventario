import { beforeEach, describe, expect, it, onTestFinished } from "vitest"
import { delay, http as msw, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { RegisterPage } from "@/pages/auth/RegisterPage"
import { AuthProvider } from "@/features/auth/AuthContext"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"
import { clearAuth } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { clearPendingInvite, savePendingInvite } from "@/features/auth/inviteHandoff"
import { clearPendingFirstItem, savePendingFirstItem } from "@/features/auth/firstItemHandoff"
import { i18next } from "@/i18n"
import csAuth from "@/i18n/locales/cs/auth.json"
import enAuth from "@/i18n/locales/en/auth.json"
import ruAuth from "@/i18n/locales/ru/auth.json"

const api = (path: string) => `${window.location.origin}/api/v1${path}`

function renderRegister() {
  return renderWithProviders({
    initialPath: "/register",
    routes: (
      <Route
        path="/register"
        element={
          <AuthProvider>
            <RegisterPage />
          </AuthProvider>
        }
      />
    ),
  })
}

beforeEach(() => {
  clearAuth()
  clearPendingInvite()
  clearPendingFirstItem()
  __resetGroupContextForTests()
  __resetHttpForTests()
  // OAuthRow (#1394) probes /auth/oauth/providers on mount. Default to an
  // empty list so the row hides itself; per-test handlers can override.
  server.use(msw.get(api("/auth/oauth/providers"), () => HttpResponse.json({ providers: [] })))
})

describe("<RegisterPage />", () => {
  it("requires terms acceptance before submitting", async () => {
    const user = userEvent.setup()
    renderRegister()
    await user.type(screen.getByTestId("name"), "Alex")
    await user.type(screen.getByTestId("email"), "alex@example.com")
    await user.type(screen.getByTestId("password"), "Secret-pw1")
    await user.click(screen.getByTestId("register-button"))
    expect(await screen.findByTestId("terms-error")).toBeInTheDocument()
  })

  it("renders the success state with the server message", async () => {
    server.use(
      msw.post(api("/register"), async ({ request }) => {
        const body = (await request.json()) as { email: string }
        expect(body.email).toBe("alex@example.com")
        return HttpResponse.json({
          message: "We've sent you a verification link.",
        })
      })
    )
    const user = userEvent.setup()
    renderRegister()
    await user.type(screen.getByTestId("name"), "Alex")
    await user.type(screen.getByTestId("email"), "alex@example.com")
    await user.type(screen.getByTestId("password"), "Secret-pw1")
    await user.click(screen.getByTestId("terms"))
    await user.click(screen.getByTestId("register-button"))
    expect(await screen.findByTestId("register-success")).toHaveTextContent(/verification link/i)
  })

  it("surfaces the server error when the API returns 400", async () => {
    server.use(
      msw.post(api("/register"), () =>
        HttpResponse.json(
          { errors: [{ detail: "Registration is currently closed" }] },
          { status: 400 }
        )
      )
    )
    const user = userEvent.setup()
    renderRegister()
    await user.type(screen.getByTestId("name"), "Alex")
    await user.type(screen.getByTestId("email"), "alex@example.com")
    await user.type(screen.getByTestId("password"), "Secret-pw1")
    await user.click(screen.getByTestId("terms"))
    await user.click(screen.getByTestId("register-button"))
    await waitFor(() =>
      expect(screen.getByTestId("server-error")).toHaveTextContent(
        /registration is currently closed/i
      )
    )
  })

  it("shows the first-item drawer + pill when a draft is pending, and registration still completes (#1988)", async () => {
    savePendingFirstItem({ draftKey: "commodity-draft:anon:create", currency: "USD", savedAt: 1 })
    server.use(
      msw.post(api("/register"), () =>
        HttpResponse.json({ message: "We've sent you a verification link." })
      )
    )
    // pointerEventsCheck:0: the drawer is modal (vaul sets pointer-events:none
    // on the page behind it), and under jsdom it never animates away — we're
    // asserting the affordances render and registration still completes, not
    // the modal's exit animation.
    const user = userEvent.setup({ pointerEventsCheck: 0 })
    renderRegister()
    // Both reassurance affordances appear for a pending anonymous draft.
    expect(await screen.findByTestId("pending-first-item-drawer")).toBeInTheDocument()
    expect(screen.getByTestId("resume-first-item-pill")).toBeInTheDocument()
    // Dismiss the drawer ("Got it"), then registration completes underneath —
    // the modal doesn't permanently gate sign-up.
    await user.click(screen.getByTestId("pending-first-item-drawer-ok"))
    await user.type(screen.getByTestId("name"), "Alex")
    await user.type(screen.getByTestId("email"), "alex@example.com")
    await user.type(screen.getByTestId("password"), "Secret-pw1")
    await user.click(screen.getByTestId("terms"))
    await user.click(screen.getByTestId("register-button"))
    // Success view replaces the form (and with it the drawer/pill).
    expect(await screen.findByTestId("register-success")).toBeInTheDocument()
    expect(screen.queryByTestId("pending-first-item-drawer")).not.toBeInTheDocument()
  })

  it("omits the first-item drawer and pill when no draft is pending", async () => {
    renderRegister()
    await screen.findByTestId("register-page")
    expect(screen.queryByTestId("pending-first-item-drawer")).not.toBeInTheDocument()
    expect(screen.queryByTestId("resume-first-item-pill")).not.toBeInTheDocument()
  })
})

async function submitRegistration() {
  const user = userEvent.setup()
  renderRegister()
  await user.type(screen.getByTestId("name"), "Alex")
  await user.type(screen.getByTestId("email"), "alex@example.com")
  await user.type(screen.getByTestId("password"), "Secret-pw1")
  await user.click(screen.getByTestId("terms"))
  await user.click(screen.getByTestId("register-button"))
  return screen.findByTestId("register-success")
}

// #3291: the server's message is English. The page shows its own copy for
// the status next to it, in the user's language.
describe("<RegisterPage /> success copy", () => {
  const catalogs = { en: enAuth, cs: csAuth, ru: ruAuth }
  // The bodies POST /register answers without an invite, as
  // go/apiserver/registration.go writes them.
  const responses = {
    verification_required: {
      message: "Registration successful. Please check your email to verify your account.",
      status: "verification_required",
    },
    approval_required: {
      message: "Registration successful. Your account is pending administrator approval.",
      status: "approval_required",
    },
  } as const
  // The body for a sign-up with a valid invite, which the page follows by
  // signing in and accepting the invitation.
  const activeResponse = {
    message: "Registration successful. You can now log in to accept the invitation.",
    status: "active",
  } as const

  describe.each(Object.keys(catalogs) as (keyof typeof catalogs)[])("in %s", (lng) => {
    const r = catalogs[lng].register
    const expected = {
      verification_required: { title: r.successTitle, body: r.verificationBody },
      approval_required: { title: r.approvalTitle, body: r.approvalBody },
    }

    it.each(Object.keys(responses) as (keyof typeof responses)[])(
      "shows the %s outcome and the next step",
      async (status) => {
        await i18next.changeLanguage(lng)
        onTestFinished(async () => {
          await i18next.changeLanguage("en")
        })
        server.use(msw.post(api("/register"), () => HttpResponse.json(responses[status])))

        const success = await submitRegistration()
        expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent(expected[status].title)
        expect(screen.getByTestId("register-success-body")).toHaveTextContent(expected[status].body)
        expect(success).not.toHaveTextContent(responses[status].message)
        // Without an invite the way on is the sign-in form.
        const back = screen.getByRole("link", { name: catalogs[lng].forgot.backToSignIn })
        expect(back).toHaveAttribute("href", "/login")
      }
    )
  })

  describe.each(Object.keys(catalogs) as (keyof typeof catalogs)[])(
    "in %s with a pending invite",
    (lng) => {
      const r = catalogs[lng].register

      async function registerFromInvite() {
        await i18next.changeLanguage(lng)
        onTestFinished(async () => {
          await i18next.changeLanguage("en")
        })
        savePendingInvite({ token: "inv-tok", groupName: "Household" })
        server.use(msw.post(api("/register"), () => HttpResponse.json(activeResponse)))
      }

      it("shows the active outcome while it joins the group", async () => {
        await registerFromInvite()
        server.use(msw.post(api("/auth/login"), () => delay("infinite")))

        const success = await submitRegistration()
        expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent(r.activeTitle)
        expect(screen.getByTestId("register-success-body")).toHaveTextContent(r.activeBody)
        expect(success).toHaveTextContent(r.joiningGroup)
        expect(success).not.toHaveTextContent(activeResponse.message)
        expect(screen.queryByTestId("auto-accept-error")).not.toBeInTheDocument()
      })

      it("keeps the active outcome above the error when joining fails", async () => {
        await registerFromInvite()
        server.use(msw.post(api("/auth/login"), () => new HttpResponse(null, { status: 500 })))

        const success = await submitRegistration()
        const error = await screen.findByTestId("auto-accept-error")
        expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent(r.activeTitle)
        expect(screen.getByTestId("register-success-body")).toHaveTextContent(r.activeBody)
        expect(error).toHaveTextContent(r.autoAcceptError)
        expect(success).not.toHaveTextContent(r.joiningGroup)
        expect(screen.getByRole("link", { name: r.signInManually })).toHaveAttribute(
          "href",
          "/login?redirect=/invite/inv-tok"
        )
      })
    }
  )

  it("keeps the approval outcome apart from the verification one", async () => {
    server.use(msw.post(api("/register"), () => HttpResponse.json(responses.approval_required)))
    const success = await submitRegistration()
    expect(success).toHaveTextContent(enAuth.register.approvalTitle)
    expect(success).not.toHaveTextContent(enAuth.register.successTitle)
    expect(success).not.toHaveTextContent(enAuth.register.verificationBody)
  })

  it("falls back to the server's message for a status it does not know", async () => {
    server.use(
      msw.post(api("/register"), () =>
        HttpResponse.json({ message: "Registration successful.", status: "something_new" })
      )
    )
    await submitRegistration()
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent(
      enAuth.register.successTitle
    )
    expect(screen.getByTestId("register-success-body")).toHaveTextContent(
      "Registration successful."
    )
  })

  it("falls back to the generic copy when the body is empty", async () => {
    server.use(msw.post(api("/register"), () => HttpResponse.json({})))
    await submitRegistration()
    expect(screen.getByTestId("register-success-body")).toHaveTextContent(
      enAuth.register.successFallback
    )
  })
})

// #3333: the server refuses a password over 72 bytes, which a Russian or Czech
// password reaches in fewer characters. The form says so in the user's
// language before anything is sent.
describe("<RegisterPage /> password byte limit", () => {
  const catalogs = { en: enAuth, cs: csAuth, ru: ruAuth }

  it.each(Object.keys(catalogs) as (keyof typeof catalogs)[])(
    "in %s, refuses a password of 37 characters that takes 73 bytes",
    async (lng) => {
      await i18next.changeLanguage(lng)
      onTestFinished(async () => {
        await i18next.changeLanguage("en")
      })
      let posted = false
      server.use(
        msw.post(api("/register"), () => {
          posted = true
          return HttpResponse.json({ message: "", status: "verification_required" })
        })
      )
      const user = userEvent.setup()
      renderRegister()
      await user.type(screen.getByTestId("name"), "Alex")
      await user.type(screen.getByTestId("email"), "alex@example.com")
      await user.type(screen.getByTestId("password"), "Пароль1" + "ж".repeat(30))
      await user.click(screen.getByTestId("terms"))
      await user.click(screen.getByTestId("register-button"))

      expect(await screen.findByTestId("password-error")).toHaveTextContent(
        catalogs[lng].validation.passwordTooLong
      )
      expect(posted).toBe(false)
    }
  )
})

// #3355: the server stores a password only with an upper-case letter, a
// lower-case letter and a digit. The form names the class that is missing, in
// the user's language, and sends nothing.
describe("<RegisterPage /> password classes", () => {
  const catalogs = { en: enAuth, cs: csAuth, ru: ruAuth }
  const cases = [
    ["no upper-case letter", "пароль-без-заглавной-1", "passwordNoUppercase"],
    ["no lower-case letter", "HESLO-BEZ-MALÝCH-1", "passwordNoLowercase"],
    ["no digit", "Password-without-digit", "passwordNoDigit"],
  ] as const

  it.each(
    (Object.keys(catalogs) as (keyof typeof catalogs)[]).flatMap((lng) =>
      cases.map(([name, password, key]) => [lng, name, password, key] as const)
    )
  )("in %s, refuses a password with %s", async (lng, _name, password, key) => {
    await i18next.changeLanguage(lng)
    onTestFinished(async () => {
      await i18next.changeLanguage("en")
    })
    let posted = false
    server.use(
      msw.post(api("/register"), () => {
        posted = true
        return HttpResponse.json({ message: "", status: "verification_required" })
      })
    )
    const user = userEvent.setup()
    renderRegister()
    await user.type(screen.getByTestId("name"), "Alex")
    await user.type(screen.getByTestId("email"), "alex@example.com")
    await user.type(screen.getByTestId("password"), password)
    await user.click(screen.getByTestId("terms"))
    await user.click(screen.getByTestId("register-button"))

    expect(await screen.findByTestId("password-error")).toHaveTextContent(
      catalogs[lng].validation[key]
    )
    expect(posted).toBe(false)
  })

  it("states the rule under the empty field", () => {
    renderRegister()
    expect(screen.getByTestId("register-password-strength-label")).toHaveTextContent(
      enAuth.passwordStrength.hint
    )
  })
})
