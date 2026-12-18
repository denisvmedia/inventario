import { useEffect, useMemo, useState } from "react"
import { useForm } from "react-hook-form"
import { zodResolver } from "@hookform/resolvers/zod"
import { Trans, useTranslation } from "react-i18next"
import { Link, useNavigate } from "react-router-dom"
import { ArrowRight, CheckCircle2, Mail, User } from "lucide-react"

import { AuthLayout } from "@/components/auth/AuthLayout"
import { OAuthRow } from "@/components/auth/OAuthRow"
import { PasswordInput } from "@/components/auth/PasswordInput"
import { PasswordStrengthMeter } from "@/components/auth/PasswordStrengthMeter"
import { Alert, AlertDescription } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import { Checkbox } from "@/components/ui/checkbox"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { useAcceptInvite } from "@/features/invite/hooks"
import { useLogin, useRegister } from "@/features/auth/hooks"
import type { RegisterResponse } from "@/features/auth/api"
import { consumePendingInvite, peekPendingInvite } from "@/features/auth/inviteHandoff"
import { peekPendingFirstItem } from "@/features/auth/firstItemHandoff"
import { PendingFirstItemDrawer } from "@/components/auth/PendingFirstItemDrawer"
import {
  ResumeFirstItemPill,
  RESUME_FIRST_ITEM_PARAM,
} from "@/components/items/ResumeFirstItemPill"
import { registerSchema, type RegisterInput } from "@/features/auth/schemas"
import { passwordRuleMessage } from "@/features/auth/passwordRule"
import { parseServerError } from "@/lib/server-error"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { FieldError } from "@/components/FieldError"

// RegisterPage — sign-up form with the optional invite-to-handoff path.
// The server returns the same generic message whether the email is taken or
// not (anti-enumeration), so we always surface success unless it 4xx/5xxs.
export function RegisterPage() {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const registerMutation = useRegister()
  const loginMutation = useLogin()
  const acceptInviteMutation = useAcceptInvite()

  const [pendingInvite] = useState(() => peekPendingInvite())
  // Anonymous first-item handoff (#1988): reassure a visitor who drafted an
  // item on the landing page that it's safe and will be added after they
  // finish signing up (the replay runs at /welcome once they're logged in).
  const [pendingFirstItem] = useState(() => peekPendingFirstItem())
  const [serverError, setServerError] = useState<string | null>(null)
  const [outcome, setOutcome] = useState<RegisterResponse | null>(null)
  const [autoAcceptError, setAutoAcceptError] = useState<string | null>(null)

  const form = useForm<RegisterInput>({
    resolver: zodResolver(registerSchema),
    defaultValues: {
      name: "",
      email: "",
      password: "",
      acceptTerms: false,
    },
  })

  const passwordValue = form.watch("password") ?? ""
  const nameValue = form.watch("name") ?? ""
  const emailValue = form.watch("email") ?? ""
  // zxcvbn flags passwords that contain the user's own name/email as weak —
  // matters for the "alex@example.com → password contains alex" case.
  const strengthInputs = useMemo(
    () => [nameValue, emailValue].map((v) => v.trim()).filter(Boolean),
    [nameValue, emailValue]
  )

  // Reset stale server error on edits.
  useEffect(() => {
    const sub = form.watch(() => {
      if (serverError) setServerError(null)
    })
    return () => sub.unsubscribe()
  }, [form, serverError])

  const isPending =
    registerMutation.isPending ||
    loginMutation.isPending ||
    acceptInviteMutation.isPending ||
    form.formState.isSubmitting

  async function onSubmit(values: RegisterInput) {
    setServerError(null)
    setAutoAcceptError(null)
    let response: RegisterResponse
    try {
      response = await registerMutation.mutateAsync({
        email: values.email.trim(),
        password: values.password,
        name: values.name.trim(),
        invite_token: pendingInvite?.token,
      })
    } catch (err) {
      const passwordRule = passwordRuleMessage(err)
      if (passwordRule) {
        form.setError("password", { type: "server", message: passwordRule }, { shouldFocus: true })
        return
      }
      setServerError(parseServerError(err, t("auth:register.errorGeneric")))
      return
    }
    setOutcome(response)
    if (pendingInvite) {
      try {
        await loginMutation.mutateAsync({
          email: values.email.trim(),
          password: values.password,
        })
        await acceptInviteMutation.mutateAsync(pendingInvite.token)
        consumePendingInvite()
        navigate("/", { replace: true })
      } catch (err) {
        setAutoAcceptError(parseServerError(err, t("auth:register.autoAcceptError")))
      }
    }
  }

  if (outcome) {
    const copy = successCopy(outcome, t)
    return (
      <AuthLayout>
        <RouteTitle title={t("stubs:register")} />
        <div className="success-message space-y-6 text-center" data-testid="register-success">
          <div className="flex justify-center">
            <div className="flex size-16 items-center justify-center rounded-full bg-primary/10">
              <CheckCircle2 className="size-8 text-primary" aria-hidden="true" />
            </div>
          </div>
          <div className="space-y-1.5">
            <h1 className="text-2xl font-semibold tracking-tight">{copy.title}</h1>
            <p className="text-sm text-muted-foreground" data-testid="register-success-body">
              {copy.body}
            </p>
          </div>
          {pendingInvite && !autoAcceptError ? (
            <p className="text-sm text-muted-foreground">{t("auth:register.joiningGroup")}</p>
          ) : null}
          {autoAcceptError ? (
            <Alert variant="destructive" data-testid="auto-accept-error">
              <AlertDescription>
                {autoAcceptError}{" "}
                <Link
                  to={`/login?redirect=/invite/${encodeURIComponent(pendingInvite?.token ?? "")}`}
                  className="font-medium underline underline-offset-4"
                >
                  {t("auth:register.signInManually")}
                </Link>
              </AlertDescription>
            </Alert>
          ) : null}
          {!pendingInvite ? (
            <p className="text-sm text-muted-foreground">
              <Link
                to="/login"
                className="font-medium text-foreground hover:underline underline-offset-4"
              >
                {t("auth:forgot.backToSignIn")}
              </Link>
            </p>
          ) : null}
        </div>
      </AuthLayout>
    )
  }

  return (
    <AuthLayout>
      <RouteTitle title={t("stubs:register")} />
      <div className="space-y-6" data-testid="register-page">
        <header className="space-y-1.5">
          <h1 className="text-2xl font-semibold tracking-tight">{t("auth:register.title")}</h1>
          <p className="text-sm text-muted-foreground">{t("auth:register.subtitle")}</p>
        </header>

        {pendingInvite ? (
          <Alert data-testid="pending-invite-banner">
            <Mail aria-hidden="true" />
            <AlertDescription>
              {t("auth:invite.joinGroup", {
                name: pendingInvite.groupName ?? "",
              })}
            </AlertDescription>
          </Alert>
        ) : null}

        {pendingFirstItem ? <PendingFirstItemDrawer /> : null}
        {pendingFirstItem ? (
          <ResumeFirstItemPill onResume={() => navigate(`/?${RESUME_FIRST_ITEM_PARAM}=1`)} />
        ) : null}

        <form
          className="register-form-content space-y-4"
          onSubmit={form.handleSubmit(onSubmit)}
          noValidate
        >
          <div className="space-y-1.5">
            <Label htmlFor="register-name">{t("auth:fields.name")}</Label>
            <div className="relative">
              <User
                aria-hidden="true"
                className="absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground"
              />
              <Input
                id="register-name"
                autoComplete="name"
                placeholder={t("auth:fields.namePlaceholder")}
                className="pl-9"
                disabled={isPending}
                aria-invalid={!!form.formState.errors.name}
                data-testid="name"
                aria-describedby={
                  form.formState.errors.name?.message ? "register-name-error" : undefined
                }
                {...form.register("name")}
              />
            </div>
            <FieldError
              id="register-name-error"
              testId="name-error"
              className="error-message"
              message={form.formState.errors.name?.message}
            />
          </div>

          <div className="space-y-1.5">
            <Label htmlFor="register-email">{t("auth:fields.email")}</Label>
            <div className="relative">
              <Mail
                aria-hidden="true"
                className="absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground"
              />
              <Input
                id="register-email"
                type="email"
                autoComplete="email"
                placeholder={t("auth:fields.emailPlaceholder")}
                className="pl-9"
                disabled={isPending}
                aria-invalid={!!form.formState.errors.email}
                data-testid="email"
                aria-describedby={
                  form.formState.errors.email?.message ? "register-email-error" : undefined
                }
                {...form.register("email")}
              />
            </div>
            <FieldError
              id="register-email-error"
              testId="email-error"
              className="error-message"
              message={form.formState.errors.email?.message}
            />
          </div>

          <div className="space-y-1.5">
            <Label htmlFor="register-password">{t("auth:fields.password")}</Label>
            <PasswordInput
              id="register-password"
              autoComplete="new-password"
              placeholder={t("auth:fields.newPasswordPlaceholder")}
              disabled={isPending}
              aria-invalid={!!form.formState.errors.password}
              data-testid="password"
              aria-describedby={
                form.formState.errors.password?.message ? "register-password-error" : undefined
              }
              {...form.register("password")}
            />
            <PasswordStrengthMeter
              password={passwordValue}
              userInputs={strengthInputs}
              testId="register-password-strength"
            />
            <FieldError
              id="register-password-error"
              testId="password-error"
              className="error-message"
              message={form.formState.errors.password?.message}
            />
          </div>

          <div className="flex items-start gap-2 pt-1">
            <Checkbox
              id="register-terms"
              checked={form.watch("acceptTerms")}
              onCheckedChange={(v) =>
                form.setValue("acceptTerms", v === true, {
                  shouldValidate: form.formState.isSubmitted,
                })
              }
              aria-invalid={!!form.formState.errors.acceptTerms}
              aria-describedby={
                form.formState.errors.acceptTerms?.message ? "register-terms-error" : undefined
              }
              data-testid="terms"
            />
            {/* Block, not the Label's default flex row: as flex items each text
                run and link keeps its longest word on one line, and together
                they can outgrow a phone screen. As prose they wrap (#3290). */}
            <Label
              htmlFor="register-terms"
              className="block min-w-0 text-sm font-normal text-muted-foreground leading-relaxed [overflow-wrap:anywhere]"
            >
              <Trans
                i18nKey="auth:register.termsAccept"
                components={{
                  // Numbered to match the placeholders in the translations:
                  // <1> is the terms link, <3> the privacy one. New tab so a
                  // half-filled registration form is not lost to a read.
                  1: (
                    <Link
                      to="/terms"
                      target="_blank"
                      rel="noreferrer"
                      className="underline underline-offset-2 hover:text-foreground"
                    />
                  ),
                  3: (
                    <Link
                      to="/privacy"
                      target="_blank"
                      rel="noreferrer"
                      className="underline underline-offset-2 hover:text-foreground"
                    />
                  ),
                }}
              />
            </Label>
          </div>
          <FieldError
            id="register-terms-error"
            testId="terms-error"
            className="error-message"
            message={form.formState.errors.acceptTerms?.message}
          />

          {serverError ? (
            <Alert variant="destructive" className="error-message" data-testid="server-error">
              <AlertDescription>{serverError}</AlertDescription>
            </Alert>
          ) : null}

          <Button
            type="submit"
            // Wraps rather than overflowing when large text makes the label
            // wider than a phone screen (#3290); one line is still 36 px.
            className="h-auto min-h-9 w-full gap-2 whitespace-normal"
            // Stay disabled until name + email + password are all non-empty
            // so the submit button only lights up when the form has minimal
            // payload. Terms acceptance is intentionally NOT in the disabled
            // condition — the button must still be clickable so the zod
            // resolver can surface a `terms-error` field message; the e2e
            // suite drives this exact path on an unchecked terms box.
            disabled={
              isPending ||
              !form.watch("name")?.trim() ||
              !form.watch("email")?.trim() ||
              !form.watch("password")
            }
            data-testid="register-button"
          >
            {isPending ? t("auth:register.submitting") : t("auth:register.submit")}
            {!isPending ? <ArrowRight className="size-4" /> : null}
          </Button>
        </form>

        <OAuthRow />

        <p className="text-center text-sm text-muted-foreground">
          {t("auth:register.alreadyHaveAccount")}{" "}
          <Link
            to="/login"
            className="font-medium text-foreground hover:underline underline-offset-4"
          >
            {t("auth:register.signIn")}
          </Link>
        </p>
      </div>
    </AuthLayout>
  )
}

// The title and body of the success screen for the outcome the server names.
// A missing or unknown status (an older server) keeps the server's message.
function successCopy(
  outcome: RegisterResponse,
  t: (key: string) => string
): { title: string; body: string } {
  switch (outcome.status) {
    case "verification_required":
      return {
        title: t("auth:register.successTitle"),
        body: t("auth:register.verificationBody"),
      }
    case "approval_required":
      return {
        title: t("auth:register.approvalTitle"),
        body: t("auth:register.approvalBody"),
      }
    case "active":
      return {
        title: t("auth:register.activeTitle"),
        body: t("auth:register.activeBody"),
      }
    default:
      return {
        title: t("auth:register.successTitle"),
        body: outcome.message || t("auth:register.successFallback"),
      }
  }
}
