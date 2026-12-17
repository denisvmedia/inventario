import { useEffect, useState } from "react"
import { useTranslation } from "react-i18next"
import { Link, useSearchParams } from "react-router-dom"
import { ArrowRight, CheckCircle2, Clock, XCircle } from "lucide-react"

import { AuthLayout } from "@/components/auth/AuthLayout"
import { Button } from "@/components/ui/button"
import { useVerifyEmail } from "@/features/auth/hooks"
import type { VerifyEmailResponse } from "@/features/auth/api"
import { HttpError, NetworkError } from "@/lib/http"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { cn } from "@/lib/utils"

type VerifyState = "verifying" | "success" | "expired" | "invalid" | "transient" | "missing"

// Heuristic: distinguish "expired" from "generic invalid" so each gets its
// own title and body. The backend
// surfaces both as 4xx with a string body, so we look at the message text.
//
// This only works because the unknown-token message no longer says "expired"
// too — it did, which classified every bad token as expired (#2096). Keep the
// two backend messages disjoint on that word.
function classifyError(err: unknown): "expired" | "invalid" | "transient" {
  // A request that never got an answer is not a verdict on the link. It used
  // to land in "invalid", telling the user their link was bad when the
  // network was (#2132).
  if (err instanceof NetworkError) return "transient"
  if (err instanceof HttpError) {
    const data = err.data
    const text = typeof data === "string" ? data : ""
    if (/expir/i.test(text)) return "expired"
    if (err.status >= 500) return "transient"
  }
  return "invalid"
}

export function VerifyEmailPage() {
  const { t } = useTranslation()
  const [params] = useSearchParams()
  const token = params.get("token") ?? ""
  const verifyMutation = useVerifyEmail()
  const [state, setState] = useState<VerifyState>(token ? "verifying" : "missing")
  const [outcome, setOutcome] = useState<VerifyEmailResponse | null>(null)

  useEffect(() => {
    // Sync external `?token=` query → local verify state, then fire the
    // mutation. The state-resets up front are part of synchronising with
    // an external system (the API).
    /* eslint-disable react-hooks/set-state-in-effect */
    if (!token) {
      setState("missing")
      setOutcome(null)
      return
    }
    // Token swap (rare, but possible if the user hand-edits the URL or the
    // route remounts with a different ?token=) — wipe the previous outcome
    // before firing the new request so the user doesn't see stale "success"
    // copy while the new token is verifying.
    setState("verifying")
    setOutcome(null)
    /* eslint-enable react-hooks/set-state-in-effect */
    let cancelled = false
    verifyMutation
      .mutateAsync(token)
      .then((response) => {
        if (cancelled) return
        setOutcome(response)
        setState("success")
      })
      .catch((err) => {
        if (cancelled) return
        setState(classifyError(err))
      })
    return () => {
      cancelled = true
    }
    // mutateAsync identity is stable per render of the mutation hook; we
    // want this effect to run on token change only.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [token])

  const config = pickConfig(state, t, outcome)

  return (
    <AuthLayout>
      <RouteTitle title={t("stubs:verifyEmail")} />
      <div
        className={cn(
          "status-message space-y-6 text-center",
          state,
          // The Vue-era class set lumped "invalid" and "expired" both under
          // `.error`; preserve that alias for selectors that don't care
          // which 4xx variant the BE returned.
          (state === "invalid" || state === "expired") && "error"
        )}
        data-testid={`verify-${state}`}
      >
        {config.icon ? (
          <div className="flex justify-center">
            <div
              className={cn("flex size-16 items-center justify-center rounded-full", config.iconBg)}
            >
              <config.icon className={cn("size-8", config.iconColor)} aria-hidden="true" />
            </div>
          </div>
        ) : null}
        <div className="space-y-1.5">
          <h1 className="text-2xl font-semibold tracking-tight">{config.title}</h1>
          <p className="text-sm text-muted-foreground">{config.body}</p>
        </div>
        {config.action ? (
          <Button asChild className="w-full gap-2">
            <Link to={config.action.to}>
              {config.action.label}
              <ArrowRight className="size-4" />
            </Link>
          </Button>
        ) : null}
        {state !== "success" && state !== "verifying" ? (
          <p className="text-sm text-muted-foreground">
            <Link
              to="/login"
              className="font-medium text-foreground hover:underline underline-offset-4"
            >
              {t("auth:verify.backToSignIn")}
            </Link>
          </p>
        ) : null}
      </div>
    </AuthLayout>
  )
}

interface ScreenConfig {
  icon: typeof CheckCircle2 | null
  iconBg: string
  iconColor: string
  title: string
  body: string
  action: { to: string; label: string } | null
}

function pickConfig(
  state: VerifyState,
  t: (key: string) => string,
  outcome: VerifyEmailResponse | null
): ScreenConfig {
  switch (state) {
    case "verifying":
      return {
        icon: null,
        iconBg: "",
        iconColor: "",
        title: t("auth:verify.verifying"),
        body: "",
        action: null,
      }
    case "success":
      return {
        icon: CheckCircle2,
        iconBg: "bg-emerald-500/10",
        iconColor: "text-emerald-500",
        ...successCopy(outcome, t),
        // Nobody is signed in yet, so the next stop is the sign-in form and
        // the label says so.
        action: { to: "/login", label: t("auth:verify.signIn") },
      }
    // An expired link and one a newer link replaced both end with a new
    // link: /resend-verification asks for the address, since the page
    // does not know it.
    case "expired":
      return {
        icon: Clock,
        iconBg: "bg-amber-500/10",
        iconColor: "text-amber-500",
        title: t("auth:verify.expiredTitle"),
        body: t("auth:verify.expiredBody"),
        action: { to: "/resend-verification", label: t("auth:verify.requestNewLink") },
      }
    case "invalid":
      return {
        icon: XCircle,
        iconBg: "bg-destructive/10",
        iconColor: "text-destructive",
        title: t("auth:verify.invalidTitle"),
        body: t("auth:verify.invalidBody"),
        action: { to: "/resend-verification", label: t("auth:verify.requestNewLink") },
      }
    case "transient":
      return {
        icon: XCircle,
        iconBg: "bg-amber-500/10",
        iconColor: "text-amber-500",
        title: t("auth:verify.transientTitle"),
        body: t("auth:verify.transientBody"),
        action: null,
      }
    case "missing":
      return {
        icon: XCircle,
        iconBg: "bg-amber-500/10",
        iconColor: "text-amber-500",
        title: t("auth:verify.missingTitle"),
        body: t("auth:verify.missingBody"),
        action: null,
      }
  }
}

// The title and body for the outcome the server names. A missing or unknown
// status (an older server) keeps the server's message.
function successCopy(
  outcome: VerifyEmailResponse | null,
  t: (key: string) => string
): { title: string; body: string } {
  switch (outcome?.status) {
    case "verified":
      return { title: t("auth:verify.successTitle"), body: t("auth:verify.verifiedBody") }
    // The address is confirmed, but the account waits for an administrator:
    // it was deactivated, or its sign-up needs approval.
    case "verified_inactive":
      return { title: t("auth:verify.successTitle"), body: t("auth:verify.verifiedInactiveBody") }
    case "already_verified":
      return {
        title: t("auth:verify.alreadyVerifiedTitle"),
        body: t("auth:verify.alreadyVerifiedBody"),
      }
    default:
      return {
        title: t("auth:verify.successTitle"),
        body: outcome?.message || t("auth:verify.successFallback"),
      }
  }
}
