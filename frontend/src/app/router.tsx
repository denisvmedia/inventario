import { Suspense, lazy } from "react"
import { Navigate, Outlet, Route, Routes, useLocation, useParams } from "react-router-dom"

import { SETTINGS_HELP_URL } from "@/lib/settings-url"
import type { Location } from "react-router-dom"

import { AuthProvider } from "@/features/auth/AuthContext"
import { BackofficeAuthProvider } from "@/features/backoffice/auth/context"
import { GroupProvider } from "@/features/group/GroupContext"
import { ProtectedRoute } from "@/components/routing/ProtectedRoute"
import { RequireBackofficeAuth } from "@/components/routing/RequireBackofficeAuth"
import { GroupRequiredRoute } from "@/components/routing/GroupRequiredRoute"
import { SectionRoute } from "@/components/routing/SectionRoute"
import { UngroupedRedirect } from "@/components/routing/UngroupedRedirect"
import { PlansRoute } from "@/components/routing/PlansRoute"
import { AdminShell } from "@/app/AdminShell"
import { Shell } from "@/app/Shell"
import { ItemBackdropContext, useItemReturn } from "@/hooks/useItemReturn"
import { ConfirmProvider } from "@/hooks/useConfirm"

// Real pages are code-split — each one becomes its own chunk so adding a
// new real page later doesn't grow the entry bundle.
// Canonicalize group bookmarks in place. Keep filters, saved views and
// anchors, and avoid a second history entry when Back leaves the inventory.
function InventoryHome() {
  const { search, hash } = useLocation()
  return <Navigate replace to={{ pathname: "commodities", search, hash }} />
}

const LocationsListPage = lazy(() =>
  import("@/pages/locations/LocationsListPage").then((m) => ({ default: m.LocationsListPage }))
)
const LocationDetailPage = lazy(() =>
  import("@/pages/locations/LocationDetailPage").then((m) => ({ default: m.LocationDetailPage }))
)
const AreaDetailPage = lazy(() =>
  import("@/pages/areas/AreaDetailPage").then((m) => ({ default: m.AreaDetailPage }))
)
const PrivacyPage = lazy(() => import("@/pages/legal/PrivacyPage"))
const TermsPage = lazy(() => import("@/pages/legal/TermsPage"))
const NotFoundPage = lazy(() =>
  import("@/pages/NotFound").then((m) => ({ default: m.NotFoundPage }))
)
const MaintenancePage = lazy(() =>
  import("@/pages/MaintenancePage").then((m) => ({ default: m.MaintenancePage }))
)
// UI Showcase is a dev-only design-system reference (#1542). Only chunked
// in when the build is a dev build — `import.meta.env.DEV` is statically
// dead-code-eliminable by Vite, so production bundles don't carry the
// showcase code at all.
const UIShowcasePage = import.meta.env.DEV
  ? lazy(() => import("@/pages/UIShowcasePage").then((m) => ({ default: m.UIShowcasePage })))
  : null
// RootGate (#1988) owns the public "/" — anonymous users see the landing
// CTA, authed users resolve to their inventory via RootRedirect (which it
// wraps in its own GroupProvider). It replaces the old nested
// "/"→RootRedirect route that lived inside the GroupRequiredRoute tree.
const RootGate = lazy(() => import("@/app/RootGate").then((m) => ({ default: m.RootGate })))
// FirstItemResolver (#1988) replays an anonymously-drafted item into the
// user's group after login. Group-exempt so a 0-group user reaches it.
const FirstItemResolver = lazy(() =>
  import("@/pages/FirstItemResolver").then((m) => ({ default: m.FirstItemResolver }))
)
const LoginPage = lazy(() =>
  import("@/pages/auth/LoginPage").then((m) => ({ default: m.LoginPage }))
)
const RegisterPage = lazy(() =>
  import("@/pages/auth/RegisterPage").then((m) => ({ default: m.RegisterPage }))
)
const ForgotPasswordPage = lazy(() =>
  import("@/pages/auth/ForgotPasswordPage").then((m) => ({ default: m.ForgotPasswordPage }))
)
const ResetPasswordPage = lazy(() =>
  import("@/pages/auth/ResetPasswordPage").then((m) => ({ default: m.ResetPasswordPage }))
)
const VerifyEmailPage = lazy(() =>
  import("@/pages/auth/VerifyEmailPage").then((m) => ({ default: m.VerifyEmailPage }))
)
const ResendVerificationPage = lazy(() =>
  import("@/pages/auth/ResendVerificationPage").then((m) => ({
    default: m.ResendVerificationPage,
  }))
)
const MagicLinkPage = lazy(() =>
  import("@/pages/auth/MagicLinkPage").then((m) => ({ default: m.MagicLinkPage }))
)
const InviteAcceptPage = lazy(() =>
  import("@/pages/auth/InviteAcceptPage").then((m) => ({ default: m.InviteAcceptPage }))
)
const NoGroupPage = lazy(() =>
  import("@/pages/NoGroupPage").then((m) => ({ default: m.NoGroupPage }))
)
const ProfilePage = lazy(() =>
  import("@/pages/ProfilePage").then((m) => ({ default: m.ProfilePage }))
)
const EditProfilePage = lazy(() =>
  import("@/pages/EditProfilePage").then((m) => ({ default: m.EditProfilePage }))
)
const SettingsPage = lazy(() =>
  import("@/pages/SettingsPage").then((m) => ({ default: m.SettingsPage }))
)
const SessionsPage = lazy(() =>
  import("@/pages/SessionsPage").then((m) => ({ default: m.SessionsPage }))
)
const ApiTokensPage = lazy(() =>
  import("@/pages/ApiTokensPage").then((m) => ({ default: m.ApiTokensPage }))
)
const LoginHistoryPage = lazy(() =>
  import("@/pages/LoginHistoryPage").then((m) => ({ default: m.LoginHistoryPage }))
)
const CreateGroupPage = lazy(() =>
  import("@/pages/groups/CreateGroupPage").then((m) => ({ default: m.CreateGroupPage }))
)
const GroupSettingsPage = lazy(() =>
  import("@/pages/groups/GroupSettingsPage").then((m) => ({ default: m.GroupSettingsPage }))
)
const MembersPage = lazy(() =>
  import("@/pages/groups/MembersPage").then((m) => ({ default: m.MembersPage }))
)
const SearchPage = lazy(() => import("@/pages/SearchPage").then((m) => ({ default: m.SearchPage })))
const CommoditiesListPage = lazy(() =>
  import("@/pages/commodities/CommoditiesListPage").then((m) => ({
    default: m.CommoditiesListPage,
  }))
)
const CommodityDetailPage = lazy(() =>
  import("@/pages/commodities/CommodityDetailPage").then((m) => ({
    default: m.CommodityDetailPage,
  }))
)
// CommodityDetailSheet is the overlay variant of the same surface
// (#1546). Mounted as a *modal* route — i.e. rendered alongside the
// list backdrop when the navigation carried `state.background`.
const CommodityDetailSheet = lazy(() =>
  import("@/pages/commodities/CommodityDetailPage").then((m) => ({
    default: m.CommodityDetailSheet,
  }))
)
// CommodityCreateModalRoute renders the create dialog as a modal
// overlay over whatever page the user was on (Reports, Locations,
// etc.). Mounted only when navigation to /commodities/new carried
// `state.background`; direct deep-links to /commodities/new fall
// through to CommoditiesListPage.
const CommodityCreateModalRoute = lazy(() =>
  import("@/pages/commodities/CommodityCreateModal").then((m) => ({
    default: m.CommodityCreateModalRoute,
  }))
)
const CommodityPrintPage = lazy(() =>
  import("@/pages/commodities/CommodityPrintPage").then((m) => ({
    default: m.CommodityPrintPage,
  }))
)
// Label print page (#2807): QR labels for items and areas, laid out at
// real size for a single label or a sheet. Inside the Shell like
// CommodityPrintPage; it portals its printed copy out of it.
const LabelPrintPage = lazy(() =>
  import("@/pages/labels/LabelPrintPage").then((m) => ({ default: m.LabelPrintPage }))
)
const FilesListPage = lazy(() =>
  import("@/pages/files/FilesListPage").then((m) => ({ default: m.FilesListPage }))
)
const FileEditPage = lazy(() =>
  import("@/pages/files/FileEditPage").then((m) => ({ default: m.FileEditPage }))
)
const TagsListPage = lazy(() =>
  import("@/pages/tags/TagsListPage").then((m) => ({ default: m.TagsListPage }))
)
const SellersListPage = lazy(() =>
  import("@/pages/sellers/SellersListPage").then((m) => ({ default: m.SellersListPage }))
)
const ItemTypesListPage = lazy(() =>
  import("@/pages/itemTypes/ItemTypesListPage").then((m) => ({ default: m.ItemTypesListPage }))
)
const CustomFieldsListPage = lazy(() =>
  import("@/pages/customFields/CustomFieldsListPage").then((m) => ({
    default: m.CustomFieldsListPage,
  }))
)
const TrashPage = lazy(() =>
  import("@/pages/trash/TrashPage").then((m) => ({ default: m.TrashPage }))
)
const LoansListPage = lazy(() =>
  import("@/pages/loans/LoansListPage").then((m) => ({ default: m.LoansListPage }))
)
const ServicesListPage = lazy(() =>
  import("@/pages/services/ServicesListPage").then((m) => ({ default: m.ServicesListPage }))
)
const MaintenanceListPage = lazy(() =>
  import("@/pages/maintenance/MaintenanceListPage").then((m) => ({
    default: m.MaintenanceListPage,
  }))
)
const IntakeSessionPage = lazy(() =>
  import("@/pages/intake/IntakeSessionPage").then((m) => ({ default: m.IntakeSessionPage }))
)
const SavedViewsPage = lazy(() =>
  import("@/pages/saved-views/SavedViewsPage").then((m) => ({ default: m.SavedViewsPage }))
)
const WarrantiesListPage = lazy(() =>
  import("@/pages/warranties/WarrantiesListPage").then((m) => ({ default: m.WarrantiesListPage }))
)
const UpcomingPage = lazy(() =>
  import("@/pages/upcoming/UpcomingPage").then((m) => ({ default: m.UpcomingPage }))
)
const WhatsNewPage = lazy(() =>
  import("@/pages/WhatsNewPage").then((m) => ({ default: m.WhatsNewPage }))
)
const InboxPage = lazy(() =>
  import("@/pages/inbox/InboxPage").then((m) => ({ default: m.InboxPage }))
)
const ExportsListPage = lazy(() =>
  import("@/pages/exports/ExportsListPage").then((m) => ({ default: m.ExportsListPage }))
)
const ExportNewPage = lazy(() =>
  import("@/pages/exports/ExportNewPage").then((m) => ({ default: m.ExportNewPage }))
)
const ExportDetailPage = lazy(() =>
  import("@/pages/exports/ExportDetailPage").then((m) => ({ default: m.ExportDetailPage }))
)
const ExportImportPage = lazy(() =>
  import("@/pages/exports/ExportImportPage").then((m) => ({ default: m.ExportImportPage }))
)
const ExportRestorePage = lazy(() =>
  import("@/pages/exports/ExportRestorePage").then((m) => ({ default: m.ExportRestorePage }))
)
// Reports subtree (#1370). The landing and the analytics overview are
// normal Shell pages; the insurance report is a print-capable page (toolbar
// hidden under @media print) mounted inside the Shell like CommodityPrintPage.
const ReportsLandingPage = lazy(() =>
  import("@/pages/reports/ReportsLandingPage").then((m) => ({ default: m.ReportsLandingPage }))
)
const ReportsAnalyticsPage = lazy(() =>
  import("@/pages/reports/ReportsAnalyticsPage").then((m) => ({ default: m.ReportsAnalyticsPage }))
)
const InsuranceReportPage = lazy(() =>
  import("@/pages/reports/InsuranceReportPage").then((m) => ({ default: m.InsuranceReportPage }))
)
// Admin subtree (#1752). The layout shell + the section/detail pages are
// each their own chunk so the admin code never weighs on a non-admin's
// entry bundle.
const AdminLayout = lazy(() =>
  import("@/pages/admin/AdminLayout").then((m) => ({ default: m.AdminLayout }))
)
const AdminTenantsPage = lazy(() =>
  import("@/pages/admin/AdminTenantsPage").then((m) => ({ default: m.AdminTenantsPage }))
)
const AdminTenantDetailPage = lazy(() =>
  import("@/pages/admin/AdminTenantDetailPage").then((m) => ({
    default: m.AdminTenantDetailPage,
  }))
)
const AdminUserDetailPage = lazy(() =>
  import("@/pages/admin/AdminUserDetailPage").then((m) => ({
    default: m.AdminUserDetailPage,
  }))
)
const AdminGroupsPage = lazy(() =>
  import("@/pages/admin/AdminGroupsPage").then((m) => ({ default: m.AdminGroupsPage }))
)
const AdminGroupDetailPage = lazy(() =>
  import("@/pages/admin/AdminGroupDetailPage").then((m) => ({
    default: m.AdminGroupDetailPage,
  }))
)
const AdminFailedJobsPage = lazy(() =>
  import("@/pages/admin/AdminFailedJobsPage").then((m) => ({ default: m.AdminFailedJobsPage }))
)
// Back-office auth plane pages (#1785 Phase 6). The login page is a
// public route; the operator-card lives under the same guard as
// /admin/*.
const BackofficeLoginPage = lazy(() =>
  import("@/pages/backoffice/BackofficeLoginPage").then((m) => ({
    default: m.BackofficeLoginPage,
  }))
)
const BackofficeMePage = lazy(() =>
  import("@/pages/backoffice/BackofficeMePage").then((m) => ({ default: m.BackofficeMePage }))
)

// AppRoutes is the full route tree for the new React frontend.
//
// Tree layout, top-down:
//   - public (no auth required): login, register, forgot-password,
//     reset-password, verify-email, resend-verification, invite/:token.
//   - auth-required, with the GroupProvider mounted so any descendant can
//     use useCurrentGroup and the http client picks up the URL slug:
//     - group-exempt onboarding-friendly routes (mirrors the legacy
//       GROUP_EXEMPT_ROUTE_NAMES list): no-group, profile, groups/new,
//       groups/:id/settings, what's new, plus the mock-only "coming soon"
//       stubs and redirects that don't need a group (plans, help).
//     - group-required routes: / (redirects to /g/<first-slug> or /no-group)
//       and the entire /g/:groupSlug/* subtree.
//   - catch-all: NotFoundPage.
//
// AuthProvider sits above <Routes> in providers.tsx; mounting it inside
// <Routes> would re-create the auth context every navigation.
export function AppRoutes() {
  // #1546 modal-routes pattern. When the navigation that landed us
  // here carried `state.background` (the items list pushes one when a
  // row is opened), we render TWO route trees: the underlying page
  // tree resolves against the saved `background` location so the list
  // stays mounted, and a separate "modal" tree resolves against the
  // current location to mount `<CommodityDetailSheet>` on top. On
  // direct landings — refresh, share, "open in new tab" — `background`
  // is undefined and the page tree resolves against the current
  // location as today, falling through to the full-page detail.
  const location = useLocation()
  useItemReturn(location)
  // Older history entries can still carry a background on an edit URL.
  // Never resolve the main tree against it for a full-page editor.
  const background = /\/commodities\/[^/]+\/edit\/?$/.test(location.pathname)
    ? undefined
    : (location.state as { background?: Location } | null)?.background
  return (
    <Suspense fallback={null}>
      <Routes location={background ?? location}>
        {/* Public — auth pages own their own full-screen layout (#1407). */}
        <Route path="/login" element={<LoginPage />} />
        <Route path="/register" element={<RegisterPage />} />
        <Route path="/forgot-password" element={<ForgotPasswordPage />} />
        <Route path="/reset-password" element={<ResetPasswordPage />} />
        <Route path="/verify-email" element={<VerifyEmailPage />} />
        <Route path="/resend-verification" element={<ResendVerificationPage />} />
        <Route path="/magic-link" element={<MagicLinkPage />} />
        <Route path="/invite/:token" element={<InviteAcceptPage />} />

        {/* Public and outside the auth flow: register makes accepting these a
            condition of signing up, so they have to be readable first. */}
        <Route path="/privacy" element={<PrivacyPage />} />
        <Route path="/terms" element={<TermsPage />} />

        {/* Maintenance is a public route — when the API returns 503 the
            http client bounces here before the auth probe even fires.
            Anything that fetches from inside this page would re-trigger
            the 503 bounce, which is why the page reads its context from
            URL params instead. #1542 / design-audit #1527. */}
        <Route path="/maintenance" element={<MaintenancePage />} />

        {/* Public "/" (#1988). RootGate decides per auth state: anonymous
            → the landing CTA ("add your first item before login"); authed
            → RootRedirect (wrapped in its own GroupProvider) which bounces
            to /g/<slug> or /no-group. Mounted ABOVE ProtectedRoute so a
            logged-out visitor reaches the landing without a /login bounce;
            the boot guard inside RootGate mirrors ProtectedRoute so a
            logged-in user refreshing on "/" never flashes the landing. */}
        <Route path="/" element={<RootGate />} />

        {/* Authenticated subtree: GroupProvider mounts once at the top so
            every protected page reads currentGroup from the same source.
            Shell (#1406) is the chrome — sidebar, top bar, palette,
            toaster, confirm — that wraps every authenticated page. Public
            routes above don't go through Shell so /login can be its own
            full-screen takeover when #1407 ships. */}
        <Route
          element={
            <ProtectedRoute>
              <GroupProvider>
                <ItemBackdropContext value={!!background}>
                  <Shell />
                </ItemBackdropContext>
              </GroupProvider>
            </ProtectedRoute>
          }
        >
          {/* Group-exempt: a logged-in user with zero groups can still reach these. */}
          <Route path="/no-group" element={<NoGroupPage />} />
          {/* Post-login replay of an anonymously-drafted item (#1988).
              Group-exempt because a brand-new user lands here with zero
              groups — the resolver creates a "Main" group, POSTs the
              stashed commodity, and uploads its pending files before
              redirecting to the item's detail page. */}
          <Route path="/welcome" element={<FirstItemResolver />} />
          <Route path="/profile" element={<ProfilePage />} />
          <Route path="/profile/edit" element={<EditProfilePage />} />
          <Route path="/profile/sessions" element={<SessionsPage />} />
          <Route path="/profile/api-tokens" element={<ApiTokensPage />} />
          <Route path="/profile/login-history" element={<LoginHistoryPage />} />
          <Route path="/settings" element={<SettingsPage />} />
          <Route path="/groups/new" element={<CreateGroupPage />} />
          <Route path="/groups/:groupId/settings" element={<GroupSettingsPage />} />
          {/* Permanent "coming soon" pages — features whose backend isn't
              implemented yet. Each links to its own per-surface tracker
              (resolved from the registry); #1417 is the umbrella aggregator
              issue, not the destination of these links. /plans is one only
              when the deployment has plans on (#1389); otherwise it
              redirects to the group home. */}
          <Route path="/plans" element={<PlansRoute />} />
          {/* /help is not its own page: everything it would hold — docs,
              shortcuts, what's new, feedback, the version footer — already
              lives in Settings → Help. The route stays so existing links and
              the sidebar's Help row keep resolving, and sends the user to
              that section (#1384). */}
          <Route path="/help" element={<Navigate to={SETTINGS_HELP_URL} replace />} />
          {/* Keyboard shortcuts (#1385) is a click-to-open modal owned
              by Shell.tsx via KeyboardShortcutsProvider, not a routed
              page — Settings → Help → Keyboard shortcuts opens it
              directly, and the global `?` keybinding works everywhere
              the Shell is mounted. */}
          {/* What's new (#1386) — the release notes this build contains,
              read from CHANGELOG.md at build time. Group-exempt; reached
              from Settings → Help and by URL. */}
          <Route path="/whats-new" element={<WhatsNewPage />} />
          {/* UI Showcase — dev-only design-system reference (#1542). The
              chunk only ships in dev builds; in prod the route is
              omitted entirely. */}
          {UIShowcasePage ? <Route path="/_dev/ui-showcase" element={<UIShowcasePage />} /> : null}

          {/* Legacy unscoped paths — Vue era didn't carry /g/:slug. The
              React router only mounts those resources under /g/:slug, so
              hardcoded URLs like /files or /commodities/abc/edit need a
              redirect sentinel. UngroupedRedirect bounces 0-group users to
              /no-group and group-having users to /g/<active-slug>/<path>. */}
          <Route path="/locations" element={<UngroupedRedirect />} />
          <Route path="/locations/*" element={<UngroupedRedirect />} />
          <Route path="/commodities" element={<UngroupedRedirect />} />
          <Route path="/commodities/*" element={<UngroupedRedirect />} />
          <Route path="/warranties" element={<UngroupedRedirect />} />
          <Route path="/warranties/*" element={<UngroupedRedirect />} />
          <Route path="/files" element={<UngroupedRedirect />} />
          <Route path="/files/*" element={<UngroupedRedirect />} />
          <Route path="/exports" element={<UngroupedRedirect />} />
          <Route path="/exports/*" element={<UngroupedRedirect />} />

          {/* Group-required: every path here is /g/:slug/* itself.
              GroupRequiredRoute bounces 0-group users to /no-group. The "/"
              redirect sentinel moved OUT of this tree to the public RootGate
              (#1988) so an anonymous visitor sees the landing instead of a
              /login bounce. */}
          <Route
            element={
              <GroupRequiredRoute>
                <Outlet />
              </GroupRequiredRoute>
            }
          >
            <Route path="/g/:groupSlug">
              <Route index element={<InventoryHome />} />
              <Route path="locations" element={<LocationsListPage />} />
              <Route path="locations/new" element={<LocationsListPage initialMode="create" />} />
              <Route path="locations/:id" element={<LocationDetailPage />} />
              <Route
                path="locations/:id/edit"
                element={<LocationDetailPage initialMode="edit" />}
              />
              <Route path="areas/:id" element={<AreaDetailPage />} />
              <Route path="areas/:id/edit" element={<AreaDetailPage initialMode="edit" />} />
              <Route path="commodities" element={<CommoditiesListPage />} />
              {/* /commodities/new mounts the same list page; the create
                  dialog opens by side effect when the URL matches. The
                  separate /edit route is folded into the detail page —
                  the user clicks "Edit" there to open the same dialog
                  in edit mode. */}
              <Route path="commodities/new" element={<CommoditiesListPage />} />
              <Route path="commodities/:id" element={<CommodityDetailPage />} />
              <Route path="commodities/:id/edit" element={<CommodityDetailPage />} />
              <Route path="commodities/:id/print" element={<CommodityPrintPage />} />
              {/* Batch intake (#2810): the review of one batch of dropped files. */}
              <Route path="intake/:id" element={<IntakeSessionPage />} />
              <Route path="labels" element={<LabelPrintPage />} />
              <Route path="files" element={<FilesListPage />} />
              <Route path="files/:id" element={<FilesListPage />} />
              <Route path="files/:id/edit" element={<FileEditPage />} />
              <Route path="tags" element={<TagsListPage />} />
              <Route path="views" element={<SavedViewsPage />} />
              <Route path="sellers" element={<SellersListPage />} />
              <Route path="item-types" element={<ItemTypesListPage />} />
              <Route path="custom-fields" element={<CustomFieldsListPage />} />
              <Route
                path="lent"
                element={
                  <SectionRoute section="loans">
                    <LoansListPage />
                  </SectionRoute>
                }
              />
              <Route path="trash" element={<TrashPage />} />
              <Route
                path="in-service"
                element={
                  <SectionRoute section="maintenance">
                    <ServicesListPage />
                  </SectionRoute>
                }
              />
              <Route path="members" element={<MembersPage />} />
              <Route path="exports" element={<ExportsListPage />} />
              <Route path="exports/new" element={<ExportNewPage />} />
              <Route path="exports/import" element={<ExportImportPage />} />
              <Route path="exports/:id" element={<ExportDetailPage />} />
              <Route path="exports/:id/restore" element={<ExportRestorePage />} />
              <Route path="search" element={<SearchPage />} />
              {/* First-class warranties shipped under #1367 — dedicated
                  list view with All/Active/Expiring/Expired tabs. The
                  inline panels on commodities detail still surface
                  per-item status alongside this group-wide page. */}
              <Route
                path="warranties"
                element={
                  <SectionRoute section="warranties">
                    <WarrantiesListPage />
                  </SectionRoute>
                }
              />
              {/* Maintenance reminders (#1368) — group-wide upcoming
                  maintenance, sorted by next_due_at. */}
              <Route
                path="maintenance"
                element={
                  <SectionRoute section="maintenance">
                    <MaintenanceListPage />
                  </SectionRoute>
                }
              />
              {/* Upcoming (#2805) — item reminders, warranty expiries, loan
                  and maintenance due dates in one date-ordered list. */}
              <Route
                path="upcoming"
                element={
                  <SectionRoute section="upcoming">
                    <UpcomingPage />
                  </SectionRoute>
                }
              />
              {/* Inbox (#2794): drafts and items marked as draft, the
                  group's unfinished work, with the step that clears each. */}
              <Route path="inbox" element={<InboxPage />} />
              {/* Reports (#1370). Landing tiles, the analytics overview and
                  the print-capable insurance report. The report reads its
                  selection (mode / item / location) from the query string. */}
              <Route path="reports" element={<ReportsLandingPage />} />
              <Route path="reports/analytics" element={<ReportsAnalyticsPage />} />
              <Route path="reports/insurance" element={<InsuranceReportPage />} />
              {/* /backup is a soft alias for /exports — the design mock's
                  "BackupView" landing page. Sidebar still labels the entry
                  "Backup" but the user lands on the unified Backup &
                  Exports page. */}
              <Route path="backup" element={<BackupRedirect />} />
            </Route>
          </Route>
        </Route>

        {/* Back-office (platform-operator) plane (#1785 Phase 6). Mounted
            OUTSIDE the tenant ProtectedRoute because a back-office
            operator is NOT required to also have a tenant session — the
            two auth planes are independent (Phase 3 hardened /admin/*
            to require a back-office plane token, rejecting tenant
            tokens). BackofficeAuthProvider wraps both the public login
            page and the gated subtree so each can read the back-office
            session state; the public page only redirects when the
            operator is already signed in. */}
        <Route element={<BackofficeProviderRoute />}>
          {/* Public login page — own URL, own layout (slate brand,
              "Back-office sign in" copy, RESTRICTED chip), own MFA
              challenge surface bound to /backoffice/auth/login/mfa. */}
          <Route path="/backoffice/login" element={<BackofficeLoginPage />} />
          {/* Gated /admin/* subtree + /backoffice/me. RequireBackofficeAuth
              replaces the previous RequireSystemAdmin guard: it bounces
              unauthenticated operators to /backoffice/login. AdminShell
              supplies the back-office chrome (operator chip, sign-out,
              impersonation banner) since the tenant Shell is unavailable
              here. AdminLayout under <Outlet /> still owns the breadcrumb
              + secondary nav. */}
          <Route
            element={
              <RequireBackofficeAuth>
                <AdminShell />
              </RequireBackofficeAuth>
            }
          >
            <Route path="/backoffice/me" element={<BackofficeMePage />} />
            <Route path="/admin" element={<AdminLayout />}>
              <Route index element={<Navigate to="/admin/tenants" replace />} />
              <Route path="tenants" element={<AdminTenantsPage />} />
              <Route path="tenants/:tenantId" element={<AdminTenantDetailPage />} />
              {/* `/admin/users` has no list page (there is no cross-tenant
                  user list). Redirect the bare path — reachable via a stale
                  bookmark from when the placeholder existed — to the admin
                  landing instead of falling through to the 404. The
                  per-user detail route below is unaffected. */}
              <Route path="users" element={<Navigate to="/admin/tenants" replace />} />
              <Route path="users/:userId" element={<AdminUserDetailPage />} />
              <Route path="groups" element={<AdminGroupsPage />} />
              <Route path="groups/:groupId" element={<AdminGroupDetailPage />} />
              <Route path="failed-jobs" element={<AdminFailedJobsPage />} />
            </Route>
          </Route>
        </Route>

        {/* Catch-all */}
        <Route path="*" element={<NotFoundPage />} />
      </Routes>

      {/* Modal overlay tree (#1546). Mounted only when the
          navigation that pushed us here carried `state.background` —
          i.e. an in-session drill-in from the items list. The print
          subroute is intentionally left out: it's a full-page-only
          surface (the user explicitly went to the print view, not a
          quick peek). Editing always uses a full page. */}
      {background ? (
        <Routes>
          <Route
            element={
              <ProtectedRoute>
                <GroupProvider>
                  {/* The page tree's <Shell /> already mounts a
                      ConfirmProvider, but the modal tree is a
                      sibling that bypasses Shell — without its own
                      provider, components inside the sheet that
                      call useConfirm() (e.g. the Delete button)
                      throw "must be used within a ConfirmProvider".
                      Per-tree provider instances are fine — the
                      sheet's confirms are scoped to the sheet, the
                      page's to the page. */}
                  <ConfirmProvider>
                    <Outlet />
                  </ConfirmProvider>
                </GroupProvider>
              </ProtectedRoute>
            }
          >
            <Route
              element={
                <GroupRequiredRoute>
                  <Outlet />
                </GroupRequiredRoute>
              }
            >
              <Route path="/g/:groupSlug/commodities/:id" element={<CommodityDetailSheet />} />
              <Route path="/g/:groupSlug/commodities/new" element={<CommodityCreateModalRoute />} />
            </Route>
          </Route>
        </Routes>
      ) : null}
    </Suspense>
  )
}

// /g/:slug/backup is a soft alias for /g/:slug/exports — the sidebar
// still calls the section "Backup" (matching the design mock) but the
// page itself lives at /exports. Kept as a redirect rather than deleted
// so deep links from older builds keep working.
function BackupRedirect() {
  const params = useParams()
  const slug = params.groupSlug ?? ""
  return <Navigate to={`/g/${encodeURIComponent(slug)}/exports`} replace />
}

// BackofficeProviderRoute mounts BackofficeAuthProvider for the entire
// back-office subtree (#1785 Phase 6) — both the public /backoffice/login
// and the gated /admin/* + /backoffice/me. A layout route element rather
// than a wrapper on the routes themselves so the provider is created once
// for the subtree (one boot probe shared by every child page) instead of
// re-instantiated per navigation. Mirrors how AuthProvider mounts at the
// providers.tsx root for the tenant plane.
function BackofficeProviderRoute() {
  return (
    <BackofficeAuthProvider>
      <Outlet />
    </BackofficeAuthProvider>
  )
}

// Re-export AuthProvider so providers.tsx wires it once at the app root.
export { AuthProvider }
