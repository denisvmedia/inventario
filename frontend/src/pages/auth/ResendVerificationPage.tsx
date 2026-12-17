import { useEffect, useState } from "react"
import { useForm } from "react-hook-form"
import { zodResolver } from "@hookform/resolvers/zod"
import { Trans, useTranslation } from "react-i18next"
import { Link, useLocation } from "react-router-dom"
import { ArrowLeft, ArrowRight, Mail } from "lucide-react"

import { AuthLayout } from "@/components/auth/AuthLayout"
import { Alert, AlertDescription } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { useResendVerification } from "@/features/auth/hooks"
import { resendVerificationSchema, type ResendVerificationInput } from "@/features/auth/schemas"
import { HttpError } from "@/lib/http"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { FieldError } from "@/components/FieldError"

// The sign-in page passes the address it was refused for, so the person
// does not type it again. Anything else in the history state is ignored.
function emailFromState(state: unknown): string {
  if (state && typeof state === "object" && "email" in state) {
    const email = (state as { email: unknown }).email
    if (typeof email === "string") return email
  }
  return ""
}

// ResendVerificationPage asks for a new email verification link. The server
// answers every address the same way, so once the request succeeds the page
// always shows the same neutral confirmation: it never says whether an
// account with that address exists or waits for its confirmation.
export function ResendVerificationPage() {
  const { t } = useTranslation()
  const location = useLocation()
  const mutation = useResendVerification()
  const [serverError, setServerError] = useState<string | null>(null)
  const [submittedEmail, setSubmittedEmail] = useState<string | null>(null)

  const form = useForm<ResendVerificationInput>({
    resolver: zodResolver(resendVerificationSchema),
    defaultValues: { email: emailFromState(location.state) },
  })

  useEffect(() => {
    const sub = form.watch(() => {
      if (serverError) setServerError(null)
    })
    return () => sub.unsubscribe()
  }, [form, serverError])

  // The endpoint shares a small per-network hourly limit with sign-up, so a
  // 429 is a likely answer and gets its own message. Every other failure
  // gets a generic one: the server's text is English and says nothing more.
  function errorMessage(err: unknown): string {
    if (err instanceof HttpError && err.status === 429) {
      return t("auth:resendVerification.errorRateLimited")
    }
    return t("auth:resendVerification.errorGeneric")
  }

  async function send(email: string): Promise<boolean> {
    setServerError(null)
    try {
      await mutation.mutateAsync(email)
      return true
    } catch (err) {
      setServerError(errorMessage(err))
      return false
    }
  }

  async function onSubmit(values: ResendVerificationInput) {
    const email = values.email.trim()
    if (await send(email)) setSubmittedEmail(email)
  }

  if (submittedEmail) {
    return (
      <AuthLayout>
        <RouteTitle title={t("stubs:resendVerification")} />
        <div className="space-y-6 text-center" data-testid="resend-verification-sent">
          <div className="flex justify-center">
            <div className="flex size-16 items-center justify-center rounded-full bg-primary/10">
              <Mail className="size-8 text-primary" aria-hidden="true" />
            </div>
          </div>
          <div className="space-y-1.5">
            <h1 className="text-2xl font-semibold tracking-tight">
              {t("auth:resendVerification.sentTitle")}
            </h1>
            <p className="text-sm text-muted-foreground">
              <Trans
                i18nKey="auth:resendVerification.sentBody"
                values={{ email: submittedEmail }}
                components={{ 1: <span className="font-medium text-foreground break-all" /> }}
              />
            </p>
          </div>
          <div className="rounded-lg border border-border bg-muted/30 p-4 text-left space-y-2">
            <p className="text-xs font-medium text-muted-foreground">
              {t("auth:forgot.didntGetEmail")}
            </p>
            <ul className="text-xs text-muted-foreground space-y-1 list-disc list-inside">
              <li>{t("auth:forgot.checkSpam")}</li>
              <li>{t("auth:forgot.makeSureCorrect")}</li>
            </ul>
            <Button
              variant="outline"
              size="sm"
              className="w-full mt-1"
              type="button"
              disabled={mutation.isPending}
              onClick={() => void send(submittedEmail)}
              data-testid="resend-verification-again"
            >
              {t("auth:resendVerification.resend")}
            </Button>
          </div>
          {serverError ? (
            <Alert variant="destructive" data-testid="resend-error">
              <AlertDescription>{serverError}</AlertDescription>
            </Alert>
          ) : null}
          <Link
            to="/login"
            className="text-sm text-muted-foreground hover:text-foreground transition-colors underline underline-offset-4"
          >
            {t("auth:forgot.backToSignIn")}
          </Link>
        </div>
      </AuthLayout>
    )
  }

  return (
    <AuthLayout>
      <RouteTitle title={t("stubs:resendVerification")} />
      <div className="space-y-6" data-testid="resend-verification-page">
        <Link
          to="/login"
          className="flex items-center gap-1.5 text-sm text-muted-foreground hover:text-foreground transition-colors"
        >
          <ArrowLeft className="size-4" aria-hidden="true" />
          {t("auth:forgot.backToSignIn")}
        </Link>
        <header className="space-y-1.5">
          <h1 className="text-2xl font-semibold tracking-tight">
            {t("auth:resendVerification.title")}
          </h1>
          <p className="text-sm text-muted-foreground">{t("auth:resendVerification.subtitle")}</p>
        </header>

        <form className="space-y-4" onSubmit={form.handleSubmit(onSubmit)} noValidate>
          <div className="space-y-1.5">
            <Label htmlFor="resend-verification-email">{t("auth:fields.email")}</Label>
            <div className="relative">
              <Mail
                aria-hidden="true"
                className="absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground"
              />
              <Input
                id="resend-verification-email"
                type="email"
                autoComplete="email"
                placeholder={t("auth:fields.emailPlaceholder")}
                className="pl-9"
                disabled={mutation.isPending}
                aria-invalid={!!form.formState.errors.email}
                data-testid="email"
                aria-describedby={
                  form.formState.errors.email?.message
                    ? "resend-verification-email-error"
                    : undefined
                }
                {...form.register("email")}
              />
            </div>
            <FieldError
              id="resend-verification-email-error"
              testId="email-error"
              message={form.formState.errors.email?.message}
            />
          </div>

          {serverError ? (
            <Alert variant="destructive" data-testid="server-error">
              <AlertDescription>{serverError}</AlertDescription>
            </Alert>
          ) : null}

          <Button
            type="submit"
            className="w-full gap-2"
            disabled={mutation.isPending}
            data-testid="submit-button"
          >
            {mutation.isPending
              ? t("auth:resendVerification.submitting")
              : t("auth:resendVerification.submit")}
            {!mutation.isPending ? <ArrowRight className="size-4" aria-hidden="true" /> : null}
          </Button>
        </form>
      </div>
    </AuthLayout>
  )
}
