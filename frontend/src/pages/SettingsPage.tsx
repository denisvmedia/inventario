import { useEffect, useRef, useState, type ReactNode } from "react"
import { useForm } from "react-hook-form"
import { zodResolver } from "@hookform/resolvers/zod"
import { useTranslation } from "react-i18next"
import { Link, useNavigate, useSearchParams } from "react-router-dom"
import {
  ArrowRight,
  Bell,
  Building2,
  Check,
  ChevronRight,
  CircleHelp,
  LogOut,
  Monitor,
  Moon,
  Palette,
  Plus,
  Shield,
  Sun,
  Trash2,
  User,
} from "lucide-react"

import { UserAvatar } from "@/components/UserAvatar"
import { FeedbackDialog } from "@/components/feedback/FeedbackDialog"
import { ConnectedAccountsCard } from "@/components/settings/ConnectedAccountsCard"
import { LeadTimeField } from "@/components/settings/LeadTimeField"
import { MFASettingsRow } from "@/components/settings/MFASettingsRow"
import {
  PERSONAL_DATA_EXPORT_ANCHOR,
  PersonalDataExportCard,
} from "@/components/settings/PersonalDataExportCard"
import { useAPITokensList } from "@/features/api-tokens/hooks"
import { useSessionsList } from "@/features/sessions/hooks"
import { CurrencyCombobox } from "@/components/CurrencyCombobox"
import { Alert, AlertDescription } from "@/components/ui/alert"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { Page, PageHeader } from "@/components/ui/page"
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import { Separator } from "@/components/ui/separator"
import { Switch } from "@/components/ui/switch"
import { useAuth } from "@/features/auth/AuthContext"
import {
  useDeleteAccount,
  useHasPassword,
  useLogout,
  useUpdateProfile,
} from "@/features/auth/hooks"
import { makeDeleteAccountSchema, type DeleteAccountInput } from "@/features/auth/schemas"
import { forgetCommoditiesViewMode } from "@/features/commodities/viewMode"
import { useFeatureFlag } from "@/features/feature-flags/hooks"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useKeyboardShortcutsDialog } from "@/features/shortcuts"
import {
  BUILTIN_LEAD_TIME_MAX_DAYS,
  DEFAULT_LOAN_LEAD_TIME,
  DEFAULT_MAINTENANCE_LEAD_TIMES,
  DEFAULT_WARRANTY_LEAD_TIMES,
  LOAN_LEAD_TIME_MAX_DAYS,
  SETTING_APPEARANCE_DEFAULT_ITEMS_VIEW,
  SETTING_APPEARANCE_LANGUAGE,
  SETTING_APPEARANCE_NUMBER_FORMAT_LOCALE,
  SETTING_APPEARANCE_PREFERRED_DISPLAY_CURRENCY,
  SETTING_NOTIFICATIONS_CHANNEL_EMAIL,
  SETTING_NOTIFICATIONS_CHANNEL_PUSH,
  SETTING_NOTIFICATIONS_ITEM_REMINDER,
  SETTING_NOTIFICATIONS_LOAN_LEAD_TIME,
  SETTING_NOTIFICATIONS_LOAN_REMINDER,
  SETTING_NOTIFICATIONS_MAINTENANCE_LEAD_TIMES,
  SETTING_NOTIFICATIONS_MAINTENANCE_REMINDER,
  SETTING_NOTIFICATIONS_PRICE_DROP,
  SETTING_NOTIFICATIONS_WARRANTY_EXPIRY,
  SETTING_NOTIFICATIONS_WARRANTY_LEAD_TIMES,
  SETTING_NOTIFICATIONS_WEEKLY_DIGEST,
  type SettingsObject,
} from "@/features/settings/api"
import { usePatchSetting, useUserSettings } from "@/features/settings/hooks"
import { useSystemInfo } from "@/features/system/hooks"
import { useWhatsNewUnread } from "@/features/whats-new/hooks"
import { WhatsNewDot } from "@/features/whats-new/WhatsNewDot"
import { useAppToast } from "@/hooks/useAppToast"
import { toastMutationError } from "@/lib/mutation-error-toast"
import { useDensity, DENSITIES, type Density } from "@/hooks/useDensity"
import { useOnboardingTourControls } from "@/hooks/useOnboardingTourControls"
import { useTheme } from "@/components/theme-provider"
import { i18next, SUPPORTED_LANGUAGES, type SupportedLanguage } from "@/i18n"
import { withGroupQuery } from "@/lib/group-aware-url"
import { formatDate } from "@/lib/intl"
import { NUMBER_FORMAT_LOCALE_OPTIONS } from "@/lib/numberFormatLocale"
import { getServerErrorCode, parseServerError } from "@/lib/server-error"
import { cn } from "@/lib/utils"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { FieldError } from "@/components/FieldError"
import { appVersion, shortAppVersion } from "@/lib/app-version"
import { withId } from "@/lib/with-id"

type SectionId = "account" | "appearance" | "notifications" | "privacy" | "help"

// Published docs site ROOT (Astro Starlight on GitHub Pages, #2146). The root
// is a generated redirect to the default version (latest stable tag, else
// `edge`), so this single URL always lands on the current docs without us
// pinning a version here. Opened in a new tab from the Help section's
// Documentation row (no longer the coming-soon /help stub, #2104).
// Update this if the docs move to a custom domain.
const DOCS_URL = "https://denisvmedia.github.io/inventario/"

interface SectionMeta {
  id: SectionId
  // Lucide icon for the nav rail.
  icon: typeof User
}

const SECTIONS: SectionMeta[] = [
  { id: "account", icon: User },
  { id: "appearance", icon: Palette },
  { id: "notifications", icon: Bell },
  { id: "privacy", icon: Shield },
  { id: "help", icon: CircleHelp },
]

// sectionFromParam maps `?section=` onto a tab. Anything unrecognized — a
// stale link, a typo, a section that used to exist — lands on Account rather
// than rendering an empty pane.
function sectionFromParam(raw: string | null): SectionId {
  const match = SECTIONS.find((s) => s.id === raw)
  return match ? match.id : "account"
}

// SettingsPage — preferences hub. Two-pane layout:
//   - left rail: section nav + sign-out shortcut
//   - right pane: the selected section's content
//
// Theme / density / locale persist to localStorage via the existing
// providers + i18next detection cache. Notifications + default-view +
// preferred-currency persist via the `/settings` endpoint
// (models.SettingsObject) keyed by (tenant_id, user_id) — see
// features/settings/api.ts. The two persistence layers are
// intentionally split: chrome-state that the UI needs synchronously
// at boot stays local; preferences that affect server-side behaviour
// (e.g. whether to send a warranty reminder email) round-trip.
export function SettingsPage() {
  const { t } = useTranslation()
  // #1888 — landing tab is Account, not Appearance: most users open
  // Preferences for email/password/MFA/profile (Account), not for theme
  // and density (Appearance). Appearance remains a sibling tab.
  //
  // The selection lives in `?section=` rather than component state so a
  // section can be linked to: /help redirects here, the sidebar's Help row
  // points at the help section, and a reload keeps the user where they were
  // instead of dropping them back on Account (#1384).
  const [searchParams, setSearchParams] = useSearchParams()
  const active = sectionFromParam(searchParams.get("section"))
  const setActive = (next: SectionId) => {
    const params = new URLSearchParams(searchParams)
    params.set("section", next)
    // Replace: switching tabs is not a navigation the back button should
    // have to walk through one step at a time.
    setSearchParams(params, { replace: true })
  }

  return (
    <>
      <RouteTitle title={t("settings:title")} />
      <Page width="wide" className="gap-8" data-testid="settings-page">
        <PageHeader title={t("settings:title")} subtitle={t("settings:subtitle")} />

        <div className="flex flex-col gap-6 md:flex-row">
          <SettingsNav active={active} onSelect={setActive} />
          <div className="min-w-0 flex-1">
            {active === "account" ? <AccountSection /> : null}
            {active === "appearance" ? <AppearanceSection /> : null}
            {active === "notifications" ? <NotificationsSection /> : null}
            {active === "privacy" ? <PrivacySection /> : null}
            {active === "help" ? <HelpSection /> : null}
          </div>
        </div>
      </Page>
    </>
  )
}

function SettingsNav({
  active,
  onSelect,
}: {
  active: SectionId
  onSelect: (id: SectionId) => void
}) {
  const { t } = useTranslation()
  const logoutMutation = useLogout()
  const navigate = useNavigate()
  // The Help tab holds the What's new row, so it carries the row's unread
  // dot too (#1386).
  const whatsNewUnread = useWhatsNewUnread()

  async function handleSignOut() {
    try {
      await logoutMutation.mutateAsync()
    } finally {
      navigate("/login")
    }
  }

  return (
    <aside className="md:w-48 md:shrink-0">
      <nav className="space-y-0.5" aria-label={t("settings:title")}>
        {SECTIONS.map(({ id, icon: Icon }) => (
          <button
            key={id}
            type="button"
            onClick={() => onSelect(id)}
            data-testid={`settings-nav-${id}`}
            data-active={active === id ? "true" : undefined}
            className={cn(
              "flex w-full items-center gap-2.5 rounded-md px-3 py-2 text-sm transition-colors",
              active === id
                ? "bg-accent text-accent-foreground font-medium"
                : "text-muted-foreground hover:bg-muted hover:text-foreground"
            )}
            aria-current={active === id ? "page" : undefined}
          >
            <Icon className="size-4 shrink-0" aria-hidden="true" />
            {t(`settings:sections.${id}`)}
            {id === "help" && whatsNewUnread ? (
              <WhatsNewDot testId="settings-nav-help-unread" />
            ) : null}
            {active === id ? (
              <ChevronRight className="ml-auto size-3.5" aria-hidden="true" />
            ) : null}
          </button>
        ))}
        <Separator className="my-2" />
        <button
          type="button"
          onClick={handleSignOut}
          disabled={logoutMutation.isPending}
          data-testid="settings-sign-out"
          className="flex w-full items-center gap-2.5 rounded-md px-3 py-2 text-sm text-destructive hover:bg-destructive/10 transition-colors disabled:opacity-50"
        >
          <LogOut className="size-4 shrink-0" aria-hidden="true" />
          {t("settings:signOut")}
        </button>
      </nav>
    </aside>
  )
}

function SectionTitle({ children }: { children: ReactNode }) {
  return <h2 className="mb-4 text-base font-semibold">{children}</h2>
}

function SettingRow({
  label,
  description,
  children,
}: {
  label: string
  description?: string
  children: ReactNode
}) {
  return (
    <div className="flex items-start justify-between gap-4 py-3.5">
      <div className="min-w-0">
        <p className="text-sm font-medium">{label}</p>
        {description ? (
          <p className="mt-0.5 text-xs leading-relaxed text-muted-foreground">{description}</p>
        ) : null}
      </div>
      <div className="shrink-0">{children}</div>
    </div>
  )
}

function AccountSection() {
  const { t } = useTranslation()
  const { user } = useAuth()
  const { groups, currentGroup, isLoading } = useCurrentGroup()
  const [deleteOpen, setDeleteOpen] = useState(false)
  // The plan badge shows only when the deployment has plans on (#1389).
  const plansEnabled = useFeatureFlag("plans")
  const memberSince = user?.created_at
    ? formatDate(user.created_at, { style: "long" })
    : t("settings:account.memberSinceUnknown")

  // Wait for the membership list to load before deciding which surface to
  // render — a `groups === undefined` state would briefly show the empty-
  // state CTA to a user who actually has groups, and vice versa.
  const groupsReady = !isLoading && Array.isArray(groups)
  const hasMemberships = groupsReady && groups.length > 0

  return (
    <div className="space-y-6" data-testid="section-account">
      <SectionTitle>{t("settings:account.title")}</SectionTitle>

      <div className="rounded-xl border border-border bg-card p-4">
        <div className="flex items-center gap-4">
          <UserAvatar
            name={user?.name}
            email={user?.email}
            src={user?.avatar_url}
            className="size-12 rounded-full"
            fallbackClassName="bg-primary text-base text-primary-foreground"
            testId="settings-account-avatar"
          />
          <div className="min-w-0 flex-1">
            <p className="truncate font-semibold">{user?.name ?? "—"}</p>
            <p className="truncate text-sm text-muted-foreground">{user?.email ?? "—"}</p>
            {plansEnabled ? (
              <Badge
                variant="secondary"
                className="mt-1 text-xs"
                data-testid="settings-account-plan-badge"
              >
                {t("settings:profile.planFree")}
              </Badge>
            ) : null}
          </div>
          <Button asChild variant="outline" size="sm">
            <Link
              to={withGroupQuery("/profile/edit", currentGroup?.slug)}
              data-testid="settings-edit-profile"
            >
              {t("settings:account.editProfile")}
            </Link>
          </Button>
        </div>
      </div>

      {groupsReady && !hasMemberships ? <NoGroupCta /> : null}

      <Separator />

      <div className="divide-y divide-border">
        <SettingRow label={t("settings:account.displayName")}>
          <span className="text-sm text-muted-foreground">{user?.name ?? "—"}</span>
        </SettingRow>
        <SettingRow label={t("settings:account.email")}>
          <span className="text-sm text-muted-foreground">{user?.email ?? "—"}</span>
        </SettingRow>
        {hasMemberships ? <DefaultGroupSelectorRow /> : null}
        <SettingRow label={t("settings:account.memberSince")}>
          <span className="text-sm text-muted-foreground">{memberSince}</span>
        </SettingRow>
        <SettingRow
          label={t("settings:account.changePassword")}
          description={t("settings:account.changePasswordDescription")}
        >
          <Button asChild variant="outline" size="sm">
            <Link
              to={withGroupQuery("/profile/edit", currentGroup?.slug)}
              data-testid="settings-change-password"
            >
              {t("settings:profile.password.title")}
            </Link>
          </Button>
        </SettingRow>
      </div>

      <PersonalDataExportCard />

      <div className="rounded-xl border border-destructive/30 bg-destructive/5 p-4 space-y-2">
        <p className="text-sm font-semibold text-destructive">
          {t("settings:account.dangerZone.title")}
        </p>
        <p className="text-xs text-muted-foreground">
          {t("settings:account.dangerZone.description")}
        </p>
        <Button
          variant="outline"
          size="sm"
          className="text-destructive border-destructive/40 hover:bg-destructive/10 gap-1.5"
          onClick={() => setDeleteOpen(true)}
          data-testid="delete-account-button"
        >
          <Trash2 className="size-3.5" aria-hidden="true" />
          {t("settings:account.dangerZone.deleteAccount")}
        </Button>
      </div>

      <DeleteAccountDialog
        open={deleteOpen}
        onOpenChange={setDeleteOpen}
        email={user?.email ?? ""}
      />
    </div>
  )
}

// DeleteAccountDialog — typed-confirmation destructive flow for #2147.
// Modeled on GroupSettingsPage's DeleteGroupDialog: the user must retype
// their own email (guards accidental clicks) and their password (the BE
// re-authenticates, except for OAuth-only users with no hash on file).
//
// OAuth-only users (useHasPassword() === false) have no password to type —
// the BE skips re-auth for them (the access token proves identity), so we
// hide the password input entirely and drop the password.min(1) rule from
// the resolver. Requiring a password in that case would make the form
// unsubmittable and lock those users out of erasing their account,
// contradicting the BE contract and GDPR intent. The DELETE then goes out
// with an empty password, which the BE accepts.
//
// Error contract (apiserver, jsonapi.Errors with dotted codes):
//   - auth.delete.invalid_password → field error on the password input.
//   - auth.delete.last_owner       → banner: transfer group ownership first.
//   - auth.delete.owns_content     → banner: you still own shared content.
//   - anything else                → generic banner.
// On every error the dialog stays open AND the user stays signed in — we
// only log out + redirect after the 204 (by which point the BE has already
// revoked the session server-side). We don't optimistically log out.
function DeleteAccountDialog({
  open,
  onOpenChange,
  email,
}: {
  open: boolean
  onOpenChange: (next: boolean) => void
  email: string
}) {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const { logout } = useAuth()
  const deleteMutation = useDeleteAccount()
  // OAuth-only users (#1394) carry no in-app password hash; the BE skips
  // re-auth for them, so we relax the password rule + hide the input below.
  const hasPassword = useHasPassword()
  const [serverError, setServerError] = useState<string | null>(null)

  const form = useForm<DeleteAccountInput>({
    resolver: zodResolver(makeDeleteAccountSchema(hasPassword)),
    defaultValues: { confirmEmail: "", password: "" },
  })

  // Reset the form whenever the dialog opens so a stale password / email
  // doesn't linger across re-opens.
  useEffect(() => {
    if (open) {
      form.reset({ confirmEmail: "", password: "" })
      // eslint-disable-next-line react-hooks/set-state-in-effect
      setServerError(null)
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps -- intentionally only re-run on open changes; form is a stable RHF handle
  }, [open])

  // goToDataExport closes the dialog and brings the "Download my data"
  // section above it into view, with focus on its first control, so the
  // user can take a copy before erasing the account (#2177). The jump runs
  // when the dialog would hand focus back to its trigger.
  const jumpToDataExport = useRef(false)
  function goToDataExport() {
    jumpToDataExport.current = true
    onOpenChange(false)
  }
  function onCloseAutoFocus(event: Event) {
    if (!jumpToDataExport.current) return
    jumpToDataExport.current = false
    const section = document.getElementById(PERSONAL_DATA_EXPORT_ANCHOR)
    if (!section) return
    event.preventDefault()
    section.scrollIntoView({ behavior: "smooth", block: "start" })
    const target = section.querySelector<HTMLElement>("button:not([disabled])") ?? section
    target.focus({ preventScroll: true })
  }

  async function onSubmit(values: DeleteAccountInput) {
    setServerError(null)
    // Client-side guard: the typed email must match the signed-in user's
    // address (case-insensitive — email is case-insensitive in practice and
    // a uppercase-mismatch typo shouldn't gate the destructive action). The
    // BE doesn't re-check this; it's purely the accidental-click guard.
    if (values.confirmEmail.trim().toLowerCase() !== email.trim().toLowerCase()) {
      form.setError("confirmEmail", { message: "auth:validation.confirmEmailMismatch" })
      return
    }
    try {
      await deleteMutation.mutateAsync({ password: values.password })
      // 204: the BE has erased the account and torn down the session. Log
      // out locally (clears tokens, drops cached user) then land on /login.
      // Always navigate even if logout() rejects — the account is already
      // gone server-side, so the user must not be stranded on a dead session.
      onOpenChange(false)
      try {
        await logout()
      } finally {
        navigate("/login")
      }
    } catch (err) {
      // Dotted-code branch off the jsonapi.Errors envelope. The dialog stays
      // open and the user stays signed in on every arm.
      const code = getServerErrorCode(err)
      if (code === "auth.delete.invalid_password") {
        form.setError("password", {
          message: t("settings:account.dangerZone.deleteDialog.wrongPassword"),
        })
        return
      }
      if (code === "auth.delete.last_owner") {
        setServerError(t("settings:account.dangerZone.deleteDialog.lastOwner"))
        return
      }
      if (code === "auth.delete.owns_content") {
        setServerError(t("settings:account.dangerZone.deleteDialog.ownsContent"))
        return
      }
      setServerError(
        parseServerError(err, t("settings:account.dangerZone.deleteDialog.errorGeneric"))
      )
    }
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent data-testid="delete-account-dialog" onCloseAutoFocus={onCloseAutoFocus}>
        <DialogHeader>
          <DialogTitle>{t("settings:account.dangerZone.deleteDialog.title")}</DialogTitle>
          <DialogDescription>
            {t("settings:account.dangerZone.deleteDialog.body")}
          </DialogDescription>
        </DialogHeader>
        <p className="text-sm text-muted-foreground" data-testid="delete-export-first">
          {t("settings:account.dangerZone.deleteDialog.exportFirst")}{" "}
          <Button
            type="button"
            variant="link"
            className="h-auto p-0 text-sm"
            onClick={goToDataExport}
            data-testid="delete-export-first-link"
          >
            {t("settings:account.dangerZone.deleteDialog.exportFirstLink")}
          </Button>
        </p>
        <form className="space-y-4" onSubmit={form.handleSubmit(onSubmit)} noValidate>
          <div className="space-y-1.5">
            <Label htmlFor="delete-account-email">
              {t("settings:account.dangerZone.deleteDialog.confirmEmailLabel")}
            </Label>
            <Input
              id="delete-account-email"
              type="email"
              autoComplete="off"
              placeholder={email}
              disabled={deleteMutation.isPending}
              aria-invalid={!!form.formState.errors.confirmEmail}
              data-testid="delete-confirm-email"
              aria-describedby={
                form.formState.errors.confirmEmail?.message
                  ? "delete-account-email-error"
                  : undefined
              }
              {...form.register("confirmEmail")}
            />
            <FieldError
              id="delete-account-email-error"
              testId="delete-confirm-email-error"
              message={form.formState.errors.confirmEmail?.message}
            />
          </div>
          {hasPassword ? (
            <div className="space-y-1.5">
              <Label htmlFor="delete-account-password">
                {t("settings:account.dangerZone.deleteDialog.passwordLabel")}
              </Label>
              <Input
                id="delete-account-password"
                type="password"
                autoComplete="current-password"
                disabled={deleteMutation.isPending}
                aria-invalid={!!form.formState.errors.password}
                data-testid="delete-password"
                aria-describedby={
                  form.formState.errors.password?.message
                    ? "delete-account-password-error"
                    : undefined
                }
                {...form.register("password")}
              />
              <FieldError
                id="delete-account-password-error"
                testId="delete-password-error"
                message={form.formState.errors.password?.message}
              />
            </div>
          ) : (
            // OAuth-only account: nothing to re-authenticate with. A short
            // note replaces the password field so the dialog doesn't look
            // like it's missing a step.
            <p className="text-xs text-muted-foreground" data-testid="delete-no-password-note">
              {t("settings:account.dangerZone.deleteDialog.noPasswordNote")}
            </p>
          )}
          {serverError ? (
            <Alert variant="destructive" data-testid="delete-server-error">
              <AlertDescription>{serverError}</AlertDescription>
            </Alert>
          ) : null}
          <DialogFooter>
            <Button
              type="button"
              variant="ghost"
              onClick={() => onOpenChange(false)}
              disabled={deleteMutation.isPending}
            >
              {t("settings:account.dangerZone.deleteDialog.cancel")}
            </Button>
            <Button
              type="submit"
              variant="destructive"
              disabled={deleteMutation.isPending}
              data-testid="delete-account-submit"
            >
              {deleteMutation.isPending
                ? t("settings:account.dangerZone.deleteDialog.deleting")
                : t("settings:account.dangerZone.deleteDialog.confirm")}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}

// DefaultGroupSelectorRow renders the inline default-group <select>. Persists
// every change via PUT /auth/me; on success the auth/group queries invalidate
// so RootRedirect / sidebar pick up the new preference. Read-only mode falls
// back to the user's saved default when groups exist but the auth layer is
// still warming up.
function DefaultGroupSelectorRow() {
  const { t } = useTranslation()
  const { user } = useAuth()
  const { groups } = useCurrentGroup()
  const updateMutation = useUpdateProfile()
  const toast = useAppToast()
  const [error, setError] = useState<string | null>(null)

  const userId = user?.id
  const currentDefault = user?.default_group_id ?? ""
  // The selector value is the user's default if it still matches a current
  // membership; otherwise it falls back to the first available group so the
  // browser doesn't show a phantom "—" item, but we never auto-PATCH on that
  // fallback (the change must come from a real user click).
  const value =
    currentDefault && groups?.some((g) => g.id === currentDefault)
      ? currentDefault
      : (groups?.[0]?.id ?? "")

  async function handleValueChange(next: string) {
    if (!next || next === currentDefault || !userId) return
    setError(null)
    try {
      // Only the group: the server keeps the stored name when none is sent.
      await updateMutation.mutateAsync({ default_group_id: next })
      toast.success(t("settings:profile.defaultGroupSaved"))
    } catch (err) {
      setError(parseServerError(err, t("settings:profile.edit.errorGeneric")))
    }
  }

  return (
    <SettingRow
      label={t("settings:profile.defaultGroup")}
      description={t("settings:profile.defaultGroupHelp")}
    >
      <div className="flex flex-col items-end gap-1">
        <Select
          value={value || undefined}
          onValueChange={handleValueChange}
          disabled={updateMutation.isPending}
        >
          <SelectTrigger
            size="sm"
            className="w-52"
            aria-label={t("settings:profile.defaultGroup")}
            data-testid="settings-default-group-select"
          >
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            {withId(groups).map((g) => (
              <SelectItem key={g.id} value={g.id}>
                {g.name}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>
        {error ? (
          <p className="text-[11px] text-destructive" data-testid="settings-default-group-error">
            {error}
          </p>
        ) : null}
      </div>
    </SettingRow>
  )
}

// NoGroupCta is the empty-state for users with zero memberships. The CTA links
// to /no-group so the same onboarding flow used at first login also serves the
// "I leaved my last group" repair case. Pending-invite surfacing is deferred
// per #1592 open-questions.
function NoGroupCta() {
  const { t } = useTranslation()

  return (
    <div
      className="rounded-xl border border-border bg-card p-5 space-y-3"
      data-testid="settings-no-groups-cta"
    >
      <div className="flex items-center gap-3">
        <div className="flex size-10 items-center justify-center rounded-lg bg-primary/10 shrink-0">
          <Building2 className="size-5 text-primary" aria-hidden="true" />
        </div>
        <div className="min-w-0">
          <p className="text-sm font-semibold">{t("settings:profile.noGroupsTitle")}</p>
          <p className="mt-0.5 text-xs text-muted-foreground leading-relaxed">
            {t("settings:profile.noGroupsHelp")}
          </p>
        </div>
      </div>
      <Button asChild className="w-full gap-2" data-testid="settings-no-groups-cta-button">
        <Link to="/no-group">
          <Plus className="size-4" aria-hidden="true" />
          {t("settings:profile.noGroupsCta")}
        </Link>
      </Button>
    </div>
  )
}

function AppearanceSection() {
  const { t, i18n } = useTranslation()
  const { theme, setTheme } = useTheme()
  const { density, setDensity } = useDensity()
  const settingsQuery = useUserSettings()
  const patchMutation = usePatchSetting()

  // Mock-spec order: Light, Dark, System (was System, Light, Dark — see
  // bonus item in design-audit #1536). The cards still render as a
  // simple radiogroup so screen readers see the same shape.
  const THEMES = [
    { id: "light" as const, icon: Sun },
    { id: "dark" as const, icon: Moon },
    { id: "system" as const, icon: Monitor },
  ]

  const currentLanguage = (i18n.resolvedLanguage ?? "en") as SupportedLanguage
  const settings = settingsQuery.data
  const defaultItemsView = settings?.appearanceDefaultItemsView ?? "grid"
  const preferredCurrency = settings?.appearancePreferredDisplayCurrency ?? ""
  // Empty-string == "auto" → currentLocale() in lib/intl.ts falls back
  // through navigator.language to i18next; persisted as an empty value
  // server-side so a future explicit pick overwrites cleanly.
  const numberFormatLocale = settings?.appearanceNumberFormatLocale ?? ""

  const onChangeRemote = (field: string, value: unknown) => {
    patchMutation.mutate(
      { field, value },
      {
        onError: (err) => toastMutationError(err, t("settings:notifications.errors.saveFailed")),
      }
    )
  }

  return (
    <div className="space-y-6" data-testid="section-appearance">
      <SectionTitle>{t("settings:appearance.title")}</SectionTitle>

      <div>
        <p className="mb-3 text-sm font-medium">{t("settings:appearance.themeLabel")}</p>
        <div className="grid grid-cols-3 gap-3" role="radiogroup">
          {THEMES.map(({ id, icon: Icon }) => (
            <button
              key={id}
              type="button"
              role="radio"
              aria-checked={theme === id}
              onClick={() => setTheme(id)}
              data-testid={`theme-${id}`}
              className={cn(
                "flex flex-col items-center gap-2 rounded-xl border-2 p-4 transition-all",
                theme === id
                  ? "border-primary bg-primary/5"
                  : "border-border hover:border-muted-foreground/40"
              )}
            >
              <Icon
                className={cn("size-5", theme === id ? "text-primary" : "text-muted-foreground")}
                aria-hidden="true"
              />
              <span
                className={cn(
                  "text-xs font-medium",
                  theme === id ? "text-primary" : "text-muted-foreground"
                )}
              >
                {t(`settings:appearance.themeOptions.${id}`)}
              </span>
              {theme === id ? (
                <span className="flex size-4 items-center justify-center rounded-full bg-primary">
                  <Check className="size-2.5 text-primary-foreground" aria-hidden="true" />
                </span>
              ) : null}
            </button>
          ))}
        </div>
      </div>

      <Separator />

      <div className="divide-y divide-border">
        <SettingRow
          label={t("settings:appearance.densityLabel")}
          description={t("settings:appearance.densityHelp")}
        >
          <Select value={density} onValueChange={(v) => setDensity(v as Density)}>
            <SelectTrigger
              size="sm"
              className="w-52"
              data-testid="density-select"
              aria-label={t("settings:appearance.densityLabel")}
            >
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {DENSITIES.map((d) => (
                <SelectItem key={d} value={d}>
                  {t(`common:shell.density${d.charAt(0).toUpperCase()}${d.slice(1)}`)}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        </SettingRow>

        <SettingRow
          label={t("settings:appearance.localeLabel")}
          description={t("settings:appearance.localeHelp")}
        >
          <Select
            value={currentLanguage}
            onValueChange={(next) => {
              // i18next-browser-languagedetector caches to localStorage at
              // key "inventario-language" — calling changeLanguage triggers
              // that cache write, so reload picks the new locale up.
              void i18next.changeLanguage(next as SupportedLanguage)
              // Persist server-side so it becomes the cross-device source of
              // truth AND the language the backend localizes emails in (#2090).
              onChangeRemote(SETTING_APPEARANCE_LANGUAGE, next)
            }}
          >
            <SelectTrigger
              size="sm"
              className="w-52"
              data-testid="locale-select"
              aria-label={t("settings:appearance.localeLabel")}
            >
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {SUPPORTED_LANGUAGES.map((lng) => (
                <SelectItem key={lng} value={lng}>
                  {t(`settings:appearance.localeOptions.${lng}`)}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        </SettingRow>

        <SettingRow
          label={t("settings:appearance.defaultViewLabel")}
          description={t("settings:appearance.defaultViewHelp")}
        >
          <Select
            value={defaultItemsView}
            onValueChange={(v) => {
              // A layout picked from the Items list toolbar on this device
              // would keep hiding the new default.
              forgetCommoditiesViewMode()
              onChangeRemote(SETTING_APPEARANCE_DEFAULT_ITEMS_VIEW, v)
            }}
            disabled={!settings}
          >
            <SelectTrigger
              size="sm"
              className="w-52"
              data-testid="default-view-select"
              aria-label={t("settings:appearance.defaultViewLabel")}
            >
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="grid">
                {t("settings:appearance.defaultViewOptions.grid")}
              </SelectItem>
              <SelectItem value="compact">
                {t("settings:appearance.defaultViewOptions.compact")}
              </SelectItem>
              <SelectItem value="list">
                {t("settings:appearance.defaultViewOptions.list")}
              </SelectItem>
            </SelectContent>
          </Select>
        </SettingRow>

        <SettingRow
          label={t("settings:appearance.preferredCurrencyLabel")}
          description={t("settings:appearance.preferredCurrencyHelp")}
        >
          <div className="w-48" data-testid="preferred-currency-row">
            <CurrencyCombobox
              value={preferredCurrency}
              onChange={(next) =>
                onChangeRemote(SETTING_APPEARANCE_PREFERRED_DISPLAY_CURRENCY, next)
              }
              disabled={!settings}
              variant="compact"
            />
          </div>
        </SettingRow>

        <SettingRow
          label={t("settings:appearance.numberFormatLocaleLabel")}
          description={t("settings:appearance.numberFormatLocaleHelp")}
        >
          {/* Radix Select forbids an empty-string item value, so the
              auto-detect option uses an "auto" sentinel mapped back to ""
              (the persisted empty value) on change and from "" on read. */}
          <Select
            value={numberFormatLocale || "auto"}
            onValueChange={(v) =>
              onChangeRemote(SETTING_APPEARANCE_NUMBER_FORMAT_LOCALE, v === "auto" ? "" : v)
            }
            disabled={!settings}
          >
            <SelectTrigger
              size="sm"
              className="w-52"
              data-testid="number-format-locale-select"
              aria-label={t("settings:appearance.numberFormatLocaleLabel")}
            >
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="auto">
                {t("settings:appearance.numberFormatLocaleOptions.auto")}
              </SelectItem>
              {NUMBER_FORMAT_LOCALE_OPTIONS.map((tag) => (
                <SelectItem key={tag} value={tag}>
                  {t(`settings:appearance.numberFormatLocaleOptions.${tag}`)}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        </SettingRow>
      </div>
    </div>
  )
}

// Defaults for each toggle when the BE has no row yet — mirrors the
// `categoryDefaults` / `channelDefaults` maps in
// go/services/notifications/preferences.go. Kept in lockstep with the BE
// so the FE shows the same checked-state on first load as the BE would
// apply on the first send.
const NOTIFICATION_FIELD_DEFAULTS: Record<string, boolean> = {
  [SETTING_NOTIFICATIONS_WARRANTY_EXPIRY]: true,
  [SETTING_NOTIFICATIONS_MAINTENANCE_REMINDER]: true,
  [SETTING_NOTIFICATIONS_LOAN_REMINDER]: true,
  [SETTING_NOTIFICATIONS_ITEM_REMINDER]: true,
  [SETTING_NOTIFICATIONS_WEEKLY_DIGEST]: true,
  [SETTING_NOTIFICATIONS_PRICE_DROP]: true,
  [SETTING_NOTIFICATIONS_CHANNEL_EMAIL]: true,
  [SETTING_NOTIFICATIONS_CHANNEL_PUSH]: false,
}

// LeadTimeConfig adds a "days before" field under a reminder row (#2805).
// A list setting holds up to five values; the loan setting holds one,
// sent as a plain number. Unset means the defaults.
interface LeadTimeConfig {
  field: string
  multiple: boolean
  max: number
  read: (s: SettingsObject) => number[] | undefined
  testId: string
}

interface NotificationRow {
  field: string
  // Settings model key — used to read the current value from the
  // SettingsObject the hook returns.
  read: (s: SettingsObject) => boolean | undefined
  labelKey: string
  descriptionKey: string
  testId: string
  leadTime?: LeadTimeConfig
}

const NOTIFICATION_GROUPS: Array<{ titleKey: string; rows: NotificationRow[] }> = [
  {
    titleKey: "settings:notifications.groups.reminders",
    rows: [
      {
        field: SETTING_NOTIFICATIONS_WARRANTY_EXPIRY,
        read: (s) => s.notificationsWarrantyExpiry,
        labelKey: "settings:notifications.rows.warrantyExpiry",
        descriptionKey: "settings:notifications.rows.warrantyExpiryDescription",
        testId: "notification-row-warranty-expiry",
        leadTime: {
          field: SETTING_NOTIFICATIONS_WARRANTY_LEAD_TIMES,
          multiple: true,
          max: BUILTIN_LEAD_TIME_MAX_DAYS,
          read: (s) => s.notificationsWarrantyLeadTimes,
          testId: "lead-times-warranty",
        },
      },
      {
        field: SETTING_NOTIFICATIONS_MAINTENANCE_REMINDER,
        read: (s) => s.notificationsMaintenanceReminder,
        labelKey: "settings:notifications.rows.maintenanceReminder",
        descriptionKey: "settings:notifications.rows.maintenanceReminderDescription",
        testId: "notification-row-maintenance-reminder",
        leadTime: {
          field: SETTING_NOTIFICATIONS_MAINTENANCE_LEAD_TIMES,
          multiple: true,
          max: BUILTIN_LEAD_TIME_MAX_DAYS,
          read: (s) => s.notificationsMaintenanceLeadTimes,
          testId: "lead-times-maintenance",
        },
      },
      {
        field: SETTING_NOTIFICATIONS_LOAN_REMINDER,
        read: (s) => s.notificationsLoanReminder,
        labelKey: "settings:notifications.rows.loanReminder",
        descriptionKey: "settings:notifications.rows.loanReminderDescription",
        testId: "notification-row-loan-reminder",
        leadTime: {
          field: SETTING_NOTIFICATIONS_LOAN_LEAD_TIME,
          multiple: false,
          max: LOAN_LEAD_TIME_MAX_DAYS,
          read: (s) =>
            s.notificationsLoanLeadTime === undefined ? undefined : [s.notificationsLoanLeadTime],
          testId: "lead-times-loan",
        },
      },
      {
        field: SETTING_NOTIFICATIONS_ITEM_REMINDER,
        read: (s) => s.notificationsItemReminder,
        labelKey: "settings:notifications.rows.itemReminder",
        descriptionKey: "settings:notifications.rows.itemReminderDescription",
        testId: "notification-row-item-reminder",
      },
    ],
  },
  {
    titleKey: "settings:notifications.groups.updates",
    rows: [
      {
        field: SETTING_NOTIFICATIONS_WEEKLY_DIGEST,
        read: (s) => s.notificationsWeeklyDigest,
        labelKey: "settings:notifications.rows.weeklyDigest",
        descriptionKey: "settings:notifications.rows.weeklyDigestDescription",
        testId: "notification-row-weekly-digest",
      },
      {
        field: SETTING_NOTIFICATIONS_PRICE_DROP,
        read: (s) => s.notificationsPriceDrop,
        labelKey: "settings:notifications.rows.priceDrop",
        descriptionKey: "settings:notifications.rows.priceDropDescription",
        testId: "notification-row-price-drop",
      },
    ],
  },
  {
    titleKey: "settings:notifications.groups.channels",
    rows: [
      {
        field: SETTING_NOTIFICATIONS_CHANNEL_EMAIL,
        read: (s) => s.notificationsChannelEmail,
        labelKey: "settings:notifications.rows.channelEmail",
        descriptionKey: "settings:notifications.rows.channelEmailDescription",
        testId: "notification-row-channel-email",
      },
      {
        field: SETTING_NOTIFICATIONS_CHANNEL_PUSH,
        read: (s) => s.notificationsChannelPush,
        labelKey: "settings:notifications.rows.channelPush",
        descriptionKey: "settings:notifications.rows.channelPushDescription",
        testId: "notification-row-channel-push",
      },
    ],
  },
]

function NotificationsSection() {
  const { t } = useTranslation()
  const settingsQuery = useUserSettings()
  const patchMutation = usePatchSetting()
  // The loan default is the server's --loan-reminder-due-soon-days.
  const systemQuery = useSystemInfo()
  const loanDefault = systemQuery.data?.loan_reminder_due_soon_days || DEFAULT_LOAN_LEAD_TIME

  const settings = settingsQuery.data

  function onToggle(field: string, next: boolean) {
    patchMutation.mutate(
      { field, value: next },
      {
        onError: (err) => toastMutationError(err, t("settings:notifications.errors.saveFailed")),
      }
    )
  }

  function leadTimeDefaults(cfg: LeadTimeConfig): number[] {
    switch (cfg.field) {
      case SETTING_NOTIFICATIONS_WARRANTY_LEAD_TIMES:
        return DEFAULT_WARRANTY_LEAD_TIMES
      case SETTING_NOTIFICATIONS_MAINTENANCE_LEAD_TIMES:
        return DEFAULT_MAINTENANCE_LEAD_TIMES
      default:
        return [loanDefault]
    }
  }

  function onSaveLeadTimes(cfg: LeadTimeConfig, value: number[] | null) {
    const payload = value === null ? null : cfg.multiple ? value : value[0]
    patchMutation.mutate(
      { field: cfg.field, value: payload },
      {
        onError: (err) => toastMutationError(err, t("settings:notifications.errors.saveFailed")),
      }
    )
  }

  if (settingsQuery.isError) {
    return (
      <div className="space-y-4" data-testid="section-notifications">
        <SectionTitle>{t("settings:notifications.title")}</SectionTitle>
        <p
          className="rounded-md border border-destructive/40 bg-destructive/5 p-4 text-sm text-destructive"
          role="alert"
          data-testid="notifications-load-error"
        >
          {t("settings:notifications.errors.loadFailed")}
        </p>
      </div>
    )
  }

  return (
    <div className="space-y-6" data-testid="section-notifications">
      <SectionTitle>{t("settings:notifications.title")}</SectionTitle>
      {NOTIFICATION_GROUPS.map((group) => (
        <div key={group.titleKey} className="space-y-2">
          <h3 className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
            {t(group.titleKey)}
          </h3>
          <div className="rounded-xl border border-border divide-y divide-border">
            {group.rows.map((row) => {
              const checked = settings
                ? (row.read(settings) ?? NOTIFICATION_FIELD_DEFAULTS[row.field])
                : NOTIFICATION_FIELD_DEFAULTS[row.field]
              return (
                <div
                  key={row.field}
                  className="flex items-start justify-between gap-4 p-4"
                  data-testid={row.testId}
                >
                  <div className="min-w-0">
                    <p className="text-sm font-medium">{t(row.labelKey)}</p>
                    <p className="mt-0.5 text-xs text-muted-foreground leading-relaxed">
                      {t(row.descriptionKey)}
                    </p>
                    {row.leadTime && settings && (
                      <LeadTimeRow
                        cfg={row.leadTime}
                        stored={row.leadTime.read(settings)}
                        defaults={leadTimeDefaults(row.leadTime)}
                        disabled={!checked}
                        onSave={(value) => row.leadTime && onSaveLeadTimes(row.leadTime, value)}
                      />
                    )}
                  </div>
                  <Switch
                    checked={checked}
                    onCheckedChange={(next) => onToggle(row.field, next)}
                    disabled={!settings}
                    aria-label={t(row.labelKey)}
                  />
                </div>
              )
            })}
          </div>
        </div>
      ))}
    </div>
  )
}

function LeadTimeRow({
  cfg,
  stored,
  defaults,
  disabled,
  onSave,
}: {
  cfg: LeadTimeConfig
  stored: number[] | undefined
  defaults: number[]
  disabled: boolean
  onSave: (value: number[] | null) => void
}) {
  const value = stored && stored.length > 0 ? stored : defaults
  return (
    <LeadTimeField
      id={`${cfg.testId}-field`}
      value={value}
      defaults={defaults}
      isCustom={stored !== undefined}
      multiple={cfg.multiple}
      max={cfg.max}
      disabled={disabled}
      onSave={onSave}
      testId={cfg.testId}
    />
  )
}

function PrivacySection() {
  const { t } = useTranslation()
  const { currentGroup } = useCurrentGroup()
  // Sessions count drives the badge on the "Active sessions" row. Loading +
  // error are intentionally silent — the row keeps the link affordance even
  // when the count can't be fetched; the page itself renders the real state.
  const sessionsQuery = useSessionsList()
  const sessionCount = sessionsQuery.data?.sessions?.length ?? 0
  // Same silent-badge rule for personal API tokens (#2808): expired tokens
  // stay listed on their page but are not counted here.
  const apiTokensQuery = useAPITokensList()
  const activeTokenCount = apiTokensQuery.data?.tokens?.filter((tk) => !tk.expired).length ?? 0

  return (
    <div className="space-y-4" data-testid="section-privacy">
      <SectionTitle>{t("settings:privacy.title")}</SectionTitle>
      <div className="rounded-xl border border-border divide-y divide-border">
        {/* MFA replaces the twoFactor stub from #1644 (#1645). The row
            renders as a plain row so it lives in the same divided card
            as the sessions/history links — the dialogs portal out via
            Radix and don't affect this layout. */}
        <MFASettingsRow />
        <PrivacyRow
          label={t("settings:privacy.rows.activeSessions")}
          description={t("settings:privacy.rows.activeSessionsDescription")}
          badge={
            sessionCount > 0
              ? t("settings:privacy.rows.activeSessionsBadge", { count: sessionCount })
              : null
          }
          badgeVariant="secondary"
          to={withGroupQuery("/profile/sessions", currentGroup?.slug)}
          testId="privacy-row-activeSessions"
        />
        <PrivacyRow
          label={t("settings:privacy.rows.loginHistory")}
          description={t("settings:privacy.rows.loginHistoryDescription")}
          badge={null}
          badgeVariant="secondary"
          to={withGroupQuery("/profile/login-history", currentGroup?.slug)}
          testId="privacy-row-loginHistory"
        />
        <PrivacyRow
          label={t("settings:privacy.rows.apiTokens")}
          description={t("settings:privacy.rows.apiTokensDescription")}
          badge={
            activeTokenCount > 0
              ? t("settings:privacy.rows.apiTokensBadge", { count: activeTokenCount })
              : null
          }
          badgeVariant="secondary"
          to={withGroupQuery("/profile/api-tokens", currentGroup?.slug)}
          testId="privacy-row-apiTokens"
        />
      </div>
      {/* Connected accounts (#1394) — only renders when the BE reports at
          least one enabled provider; otherwise the card hides itself so
          the section stays compact for deployments without OAuth. */}
      <ConnectedAccountsCard />
    </div>
  )
}

interface PrivacyRowProps {
  label: string
  description: string
  badge: string | null
  badgeVariant: "outline" | "secondary"
  to: string | null
  testId: string
}

function PrivacyRow({ label, description, badge, badgeVariant, to, testId }: PrivacyRowProps) {
  const inner = (
    <>
      <div className="text-left">
        <p className="text-sm font-medium">{label}</p>
        <p className="text-xs text-muted-foreground mt-0.5">{description}</p>
      </div>
      <div className="flex items-center gap-2">
        {badge ? (
          <Badge variant={badgeVariant} className="text-xs">
            {badge}
          </Badge>
        ) : null}
        {to ? <ChevronRight className="size-4 text-muted-foreground" aria-hidden="true" /> : null}
      </div>
    </>
  )
  if (!to) {
    return (
      <div
        className="flex items-center justify-between p-4"
        data-testid={testId}
        aria-disabled="true"
      >
        {inner}
      </div>
    )
  }
  return (
    <Link
      to={to}
      data-testid={testId}
      className="flex items-center justify-between p-4 text-left transition-colors hover:bg-muted/50"
    >
      {inner}
    </Link>
  )
}

function HelpSection() {
  const { t } = useTranslation()
  const shortcutsDialog = useKeyboardShortcutsDialog()
  const tourControls = useOnboardingTourControls()
  const [feedbackOpen, setFeedbackOpen] = useState(false)
  const { currentGroup } = useCurrentGroup()
  const whatsNewUnread = useWhatsNewUnread()

  // Five rows: docs (#2104 — opens the end-user "Getting started" guide in
  // a new tab; the row no longer points at the coming-soon /help stub, though
  // the /help route still exists), the product tour (#2787 — restarts the
  // OnboardingTour overlay, the same action as the user-menu entry; disabled
  // with the reason while the tour cannot start), shortcuts (#1385 — opens
  // the cheat-sheet modal in-place), what's new (#1386 — opens the in-app
  // /whats-new page; carries a marketing v{Major.Minor} badge per
  // design-audit #1536 and a dot while a release is unread), and
  // "Contact support / share feedback" (#1387 —
  // opens the FeedbackDialog in-place). The dialog's "Question" type doubles
  // as the contact-support channel, so the former static mailto row was
  // folded into this single entry point.
  type HelpRowKey = "documentation" | "tour" | "shortcuts" | "whatsNew" | "feedback"
  // `href: "modal:shortcuts"` → renders a click-to-open <button> wired
  //   to the keyboard-shortcuts dialog. `href: "modal:feedback"` →
  //   opens the FeedbackDialog, `href: "modal:tour"` the product tour.
  //   An `http(s)` href → external <a> opening in a new tab. Anything
  //   else → in-app <Link>. Using a sentinel string keeps the row map
  //   flat and the renderer easy to follow.
  const rows: Array<{ key: HelpRowKey; href: string }> = [
    { key: "documentation", href: DOCS_URL },
    { key: "tour", href: "modal:tour" },
    { key: "shortcuts", href: "modal:shortcuts" },
    { key: "whatsNew", href: withGroupQuery("/whats-new", currentGroup?.slug) },
    { key: "feedback", href: "modal:feedback" },
  ]
  // Why the tour row is disabled, shown in place of its description.
  const tourBlockedReason =
    tourControls.blocker === "noGroup"
      ? t("settings:help.rows.tourNeedsGroup")
      : tourControls.blocker === "narrowScreen"
        ? t("settings:help.rows.tourNeedsWideScreen")
        : null

  const versionShort = shortAppVersion()

  return (
    <div className="space-y-4" data-testid="section-help">
      <SectionTitle>{t("settings:help.title")}</SectionTitle>
      <div className="rounded-xl border border-border divide-y divide-border">
        {rows.map(({ key, href }) => {
          // Three-arm union: modal trigger (in-app dialog), external link
          // (opens in a new tab), or in-app route. All use the same chrome
          // — chevron-right + label + description. The version Badge only
          // renders on the "whatsNew" row, and only for a release build:
          // "dev", "edge" or "pr-123" have no version to show.
          const labelKey = key
          const isModal = href.startsWith("modal:")
          const isExternal = /^https?:\/\//.test(href)
          const blockedReason = key === "tour" ? tourBlockedReason : null
          const RowInner = (
            <>
              <div className="flex items-center gap-2">
                <p className={cn("text-sm font-medium", blockedReason && "text-muted-foreground")}>
                  {t(`settings:help.rows.${labelKey}`)}
                </p>
                {labelKey === "whatsNew" && versionShort ? (
                  <Badge variant="secondary" data-testid="help-row-whatsNew-badge">
                    {t("settings:help.rows.whatsNewBadge", { version: versionShort })}
                  </Badge>
                ) : null}
                {labelKey === "whatsNew" && whatsNewUnread ? (
                  <WhatsNewDot testId="help-row-whatsNew-unread" />
                ) : null}
              </div>
              <p className="mt-0.5 text-xs text-muted-foreground">
                {blockedReason ?? t(`settings:help.rows.${labelKey}Description`)}
              </p>
            </>
          )
          if (isModal) {
            const modalTarget = href.slice("modal:".length)
            return (
              <button
                key={key}
                type="button"
                disabled={blockedReason !== null}
                onClick={() => {
                  if (modalTarget === "shortcuts") shortcutsDialog.setOpen(true)
                  else if (modalTarget === "feedback") setFeedbackOpen(true)
                  else if (modalTarget === "tour") tourControls.restart()
                }}
                data-testid={`help-row-${key}`}
                className="flex w-full items-center justify-between p-4 text-left transition-colors hover:bg-muted/50 disabled:cursor-not-allowed disabled:hover:bg-transparent"
              >
                <div>{RowInner}</div>
                <ArrowRight className="size-4 text-muted-foreground" aria-hidden="true" />
              </button>
            )
          }
          if (isExternal) {
            return (
              <a
                key={key}
                href={href}
                target="_blank"
                rel="noreferrer noopener"
                data-testid={`help-row-${key}`}
                className="flex items-center justify-between p-4 text-left transition-colors hover:bg-muted/50"
              >
                <div>{RowInner}</div>
                <ArrowRight className="size-4 text-muted-foreground" aria-hidden="true" />
              </a>
            )
          }
          return (
            <Link
              key={key}
              to={href}
              data-testid={`help-row-${key}`}
              className="flex items-center justify-between p-4 text-left transition-colors hover:bg-muted/50"
            >
              <div>{RowInner}</div>
              <ArrowRight className="size-4 text-muted-foreground" aria-hidden="true" />
            </Link>
          )
        })}
      </div>
      <p className="text-center text-xs text-muted-foreground" data-testid="settings-help-version">
        {t("settings:help.version", { version: appVersion() })}
      </p>
      <FeedbackDialog open={feedbackOpen} onOpenChange={setFeedbackOpen} />
    </div>
  )
}
