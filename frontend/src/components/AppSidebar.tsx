import {
  BellRing,
  TriangleAlert,
  CalendarClock,
  ChevronsUpDown,
  CircleHelp,
  FileBarChart,
  FolderOpen,
  HandCoins,
  HardDriveDownload,
  Inbox,
  ListPlus,
  LogOut,
  MapPin,
  Package,
  Plus,
  Settings,
  Shapes,
  ShieldCheck,
  SlidersHorizontal,
  Sparkles,
  Store,
  Tag,
  Trash2,
  User,
  Users,
  Wrench,
  type LucideIcon,
} from "lucide-react"
import { Link, useLocation, useMatch, useNavigate } from "react-router-dom"
import { useTranslation } from "react-i18next"

import { useGuardedAction } from "@/hooks/HistoryGuardContext"
import {
  Sidebar,
  SidebarContent,
  SidebarFooter,
  SidebarGroup,
  SidebarGroupContent,
  SidebarGroupLabel,
  SidebarHeader,
  SidebarMenu,
  SidebarMenuBadge,
  SidebarMenuButton,
  SidebarMenuItem,
  SidebarRail,
  useSidebar,
} from "@/components/ui/sidebar"
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu"
import { AppLogo } from "@/components/AppLogo"
import { GroupSelector } from "@/components/GroupSelector"
import { UserAvatar } from "@/components/UserAvatar"
import { Button } from "@/components/ui/button"
import { cn } from "@/lib/utils"
import { withGroupQuery } from "@/lib/group-aware-url"
import { SETTINGS_HELP_URL } from "@/lib/settings-url"
import { useNavLabel } from "@/lib/nav-labels"
import { useAuth } from "@/features/auth/AuthContext"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useGroupPermissions } from "@/features/group/roles"
import { useGroupMigrationLock } from "@/features/currency-migration/lock"
import { useNavigationTotals, type NavTotals } from "@/hooks/useNavigationTotals"
import { useWhatsNewUnread } from "@/features/whats-new/hooks"
import { WhatsNewDot, WhatsNewUnreadLabel } from "@/features/whats-new/WhatsNewDot"
import { SidebarSavedViews } from "@/features/saved-views/SidebarSavedViews"
import type { LocationGroup } from "@/features/group/api"
import { isSectionHidden, type GroupSection } from "@/features/group/sections"

interface NavEntry {
  // Full translation key (namespace-qualified, e.g. "common:nav.items").
  // Resolved via the useNavLabel hook so each cell-arm is a literal t() call
  // the i18next-cli extractor can verify against the catalog. See
  // src/lib/nav-labels.ts for the matching switch.
  labelKey: string
  // Path resolver — receives the active group (null when the user has none
  // yet). Inventory/Manage entries return null without a group; Personal
  // entries always resolve, but pin the active group via ?g=<slug> so the
  // sidebar keeps its group-aware nav after the user clicks Profile.
  to: (group: LocationGroup | null) => string | null
  icon: LucideIcon
  // Optional product-tour selector — when set, the rendered Link
  // carries `data-tour="<tourKey>"` so the OnboardingTour overlay
  // (#1543) can target it. Only the rows the tour walks through need
  // one.
  tourKey?: string
  badge?: keyof NavTotals
  // The group section the entry belongs to. The row leaves the sidebar
  // while the active group hides that section (#1607).
  section?: GroupSection
}

// Three sidebar groups mirror the legacy Vue + design-mock layout:
//   Inventory — daily-use group-scoped pages
//   Manage    — group-admin pages
//   Personal  — user-scoped pages (no group needed)
//
// Inventory + Manage entries hide entirely when there's no active group:
// rendering "/g/" links with no slug would 404. Personal entries always
// render — they're reachable for zero-group users too — and just append
// `?g=<slug>` when there IS a group, so navigating into them doesn't
// drop the user out of their group context.
const INVENTORY: NavEntry[] = [
  {
    labelKey: "common:nav.items",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/commodities` : null),
    icon: Package,
    tourKey: "nav-items",
  },
  {
    labelKey: "common:nav.inbox",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/inbox` : null),
    icon: Inbox,
    badge: "inbox",
  },
  {
    labelKey: "common:nav.locations",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/locations` : null),
    icon: MapPin,
    tourKey: "nav-locations",
  },
  {
    labelKey: "common:nav.upcoming",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/upcoming` : null),
    icon: BellRing,
    section: "upcoming",
  },
  {
    labelKey: "common:nav.warranties",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/warranties` : null),
    icon: ShieldCheck,
    badge: "warranties",
    tourKey: "nav-warranties",
    section: "warranties",
  },
  {
    labelKey: "common:nav.maintenance",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/maintenance` : null),
    icon: CalendarClock,
    section: "maintenance",
  },
  {
    labelKey: "common:nav.lent",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/lent` : null),
    icon: HandCoins,
    badge: "loans",
    section: "loans",
  },
  {
    labelKey: "common:nav.inService",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/in-service` : null),
    icon: Wrench,
    badge: "services",
    section: "maintenance",
  },
]

const MANAGE: NavEntry[] = [
  {
    labelKey: "common:nav.tags",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/tags` : null),
    icon: Tag,
  },
  {
    labelKey: "common:nav.sellers",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/sellers` : null),
    icon: Store,
  },
  {
    labelKey: "common:nav.itemTypes",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/item-types` : null),
    icon: Shapes,
  },
  {
    labelKey: "common:nav.customFields",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/custom-fields` : null),
    icon: ListPlus,
  },
  {
    labelKey: "common:nav.files",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/files` : null),
    icon: FolderOpen,
    tourKey: "nav-files",
  },
  {
    labelKey: "common:nav.members",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/members` : null),
    icon: Users,
  },
  {
    labelKey: "common:nav.backup",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/exports` : null),
    icon: HardDriveDownload,
  },
  {
    // Settings is the real GroupSettingsPage at /groups/:id/settings —
    // identity, currency, danger zone. Path uses :id (no ?g=) because
    // GroupContext resolves the active group via the id alone.
    labelKey: "common:nav.system",
    to: (g) => (g?.id ? `/groups/${encodeURIComponent(g.id)}/settings` : null),
    icon: Settings,
  },
  {
    // Deleted items and files wait here until restored or purged.
    labelKey: "common:nav.trash",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/trash` : null),
    icon: Trash2,
  },
]

// Reports section (#1370). Group-scoped, like Inventory/Manage — hides
// entirely without an active group. A single entry today (the Reports
// landing); the landing lists the individual report types.
const REPORTS: NavEntry[] = [
  {
    labelKey: "common:nav.reports",
    to: (g) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/reports` : null),
    icon: FileBarChart,
    tourKey: "nav-reports",
  },
]

// Personal section: Profile + Preferences. Path is group-exempt (mounted
// at /profile and /settings, not under /g/:slug/*) so a zero-group user
// can reach them, but for users with ≥1 groups we append ?g=<slug> so
// navigating in keeps the rest of the sidebar populated.
const PERSONAL: NavEntry[] = [
  { labelKey: "common:nav.profile", to: (g) => withGroupQuery("/profile", g?.slug), icon: User },
  {
    labelKey: "common:nav.preferences",
    to: (g) => withGroupQuery("/settings", g?.slug),
    icon: SlidersHorizontal,
  },
]

// There is deliberately no admin entry here. #1785 moved /admin/* behind
// the back-office auth plane, which is a separate identity with its own
// login at /backoffice/login — a tenant session cannot reach it whatever
// grants it holds. A link from this sidebar would bounce the user to a
// login screen for a plane they may have no account on (#2475).
interface NavRowProps {
  entry: NavEntry
  totals?: NavTotals
  group: LocationGroup | null
  onNavigate: () => void
}

// A "section root" is a top-level entry whose target has subroutes that
// should keep the row highlighted (e.g. `/g/:slug/locations` should stay
// active on `/g/:slug/locations/new`, `/g/:slug/locations/:id`, etc.).
function isGroupSectionRoute(target: string): boolean {
  const segments = target.split("/").filter(Boolean)
  return segments[0] === "g" && segments.length >= 3
}

function NavRow({ entry, group, onNavigate, totals }: NavRowProps) {
  const target = entry.to(group)
  // useMatch matches against pathname only (it ignores query strings), so
  // the ?g=<slug> suffix on Personal entries doesn't disturb the pattern.
  // Strip it anyway for the section-root detection — `isGroupSectionRoute`
  // expects a clean path.
  const targetPath = target ? target.split("?")[0]! : null
  // useMatch must be called unconditionally (hooks rules). For a section
  // root we match the prefix (`/g/:slug/locations/*`) so subroutes count
  // as the same section; for everything else we match the exact path.
  const matchPattern = targetPath
    ? isGroupSectionRoute(targetPath)
      ? `${targetPath}/*`
      : targetPath
    : "__never_match__"
  const match = useMatch(matchPattern)
  const area = useMatch("/g/:groupSlug/areas/*")
  const label = useNavLabel(entry.labelKey)
  const { t } = useTranslation()
  if (!target || !targetPath) return null
  const Icon = entry.icon
  // Area routes are siblings of /locations but belong to its navigation tree.
  const isActive =
    !!match ||
    (entry.labelKey === "common:nav.locations" && !!area && area.params.groupSlug === group?.slug)
  const counts = entry.badge ? totals?.[entry.badge] : undefined
  let name = label
  let suffix
  let attention = false
  if (counts?.kind === "tracking") {
    const { open, overdue } = counts
    attention = overdue > 0
    name = `${label}, ${t("common:nav.openCount", { total: open })}, ${t("common:nav.overdueCount", { total: overdue })}`
    suffix = (
      <span aria-hidden="true">
        {" "}
        ({open}) <span className={attention ? "text-destructive" : undefined}>({overdue})</span>
      </span>
    )
  } else if (counts && counts.total > 0) {
    const { total } = counts
    const inbox = counts.kind === "inbox"
    attention = inbox
    const detail = inbox
      ? t("inbox:sidebarCount", { count: total })
      : t("common:nav.expiringCount", { total })
    name = `${label}, ${detail}`
    suffix = (
      <span aria-hidden="true">
        {" "}
        {inbox ? null : <TriangleAlert className="inline size-3.5 text-status-expiring" />} (
        <span data-testid={inbox ? "sidebar-inbox-count" : "sidebar-warranty-count"}>{total}</span>)
      </span>
    )
  }
  return (
    <SidebarMenuItem>
      <SidebarMenuButton asChild tooltip={name} isActive={isActive}>
        <Link
          to={target}
          aria-label={name}
          aria-current={isActive ? "page" : undefined}
          onClick={onNavigate}
          data-tour={entry.tourKey}
        >
          <Icon className="size-4" aria-hidden="true" />
          <span className={cn("tabular-nums", attention && "font-bold")}>
            {label}
            {suffix}
          </span>
        </Link>
      </SidebarMenuButton>
    </SidebarMenuItem>
  )
}

interface AppSidebarProps {
  // Optional callback wired from Shell so the user menu can re-launch the
  // product tour without AppSidebar owning the tour state itself.
  // #1543 / design-audit #1527.
  onRestartTour?: () => void
}

export function AppSidebar({ onRestartTour }: AppSidebarProps = {}) {
  const { isMobile, setOpenMobile, state } = useSidebar()
  const { user, logout } = useAuth()
  const { groups, currentGroup } = useCurrentGroup()
  const { canEditContent } = useGroupPermissions()
  const migrationLock = useGroupMigrationLock()
  const navigate = useNavigate()
  const guard = useGuardedAction()
  const location = useLocation()
  const { t } = useTranslation()
  // Help leads to Settings → Help, where the What's new row is, so it
  // carries that row's unread dot (#1386).
  const whatsNewUnread = useWhatsNewUnread()

  // Inventory + Group(Manage) entries all require an active group to resolve
  // (`/g/<slug>/...`), so rendering empty section headers when the user
  // belongs to zero groups leaves two label-only orphans in the sidebar
  // (#1886). `groups === undefined` means the list is still loading — we
  // keep the sections mounted in that case so first paint doesn't flash
  // "no sections → sections" once the cache settles. Personal stays
  // always-on (its entries are path-clean and resolve without a group).
  const showGroupSections = groups === undefined || groups.length > 0
  const totals = useNavigationTotals()

  function closeMobileSidebar() {
    if (isMobile) setOpenMobile(false)
  }

  // Add-item entry-point. Mirrors the design-mock AppSidebar: a primary
  // button under the group switcher that drills into the commodity-create
  // dialog via the /commodities/new side-effect route. Hidden when there
  // is no active group (the destination needs a slug) and disabled while
  // a currency migration locks writes for the active group.
  // Offered only to a role that adds items (features/group/roles.ts).
  const addItemHref =
    currentGroup?.slug && canEditContent
      ? `/g/${encodeURIComponent(currentGroup.slug)}/commodities/new`
      : null
  const addItemLabel = t("commodities:list.addItem")

  // The bottom-of-sidebar user button. The label falls back to the email's
  // local part when the user's display name isn't set yet.
  const displayName = user?.name?.trim() || user?.email?.split("@")[0] || ""

  return (
    <Sidebar collapsible="icon">
      {/* `data-tour="welcome"` is the target for the first OnboardingTour
          step (#1543). The welcome step uses placement="center" so the
          target lookup can miss without breaking layout, but anchoring
          it on the header keeps the highlight ring near the brand. */}
      <SidebarHeader className="border-b border-sidebar-border" data-tour="welcome">
        <div
          className={cn(
            "flex h-10 items-center",
            isMobile || state === "expanded" ? "px-3" : "justify-center px-0"
          )}
        >
          <Link
            to="/"
            onClick={closeMobileSidebar}
            className="rounded-md focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
          >
            <AppLogo className={cn(state === "collapsed" && !isMobile && "[&_span]:hidden")} />
          </Link>
        </div>
        <div className="px-2 group-data-[collapsible=icon]:px-0">
          <GroupSelector />
        </div>
        {addItemHref ? (
          <div className="px-2 pb-2 group-data-[collapsible=icon]:px-0">
            {/* Render as a real <button> (not Button asChild + Link) so
                the cursor matches the design-mock AppSidebar exactly:
                Tailwind v4 preflight drops `cursor: pointer` from
                buttons, so anchors (which keep the browser default)
                would visually diverge here. We navigate imperatively
                in onClick. aria-disabled (not disabled) keeps the
                title tooltip reachable during a migration lock —
                ui/Button's `disabled:pointer-events-none` would
                otherwise swallow it; aria-label keeps the control
                accessible in icon-only collapsed mode where the
                text span is hidden. */}
            <Button
              size="sm"
              data-testid="sidebar-add-item"
              data-tour="add-item"
              aria-label={addItemLabel}
              aria-disabled={migrationLock.locked || undefined}
              title={migrationLock.locked ? t("errors:lockedDuringMigration") : undefined}
              onClick={() => {
                if (migrationLock.locked) return
                closeMobileSidebar()
                // Pass `state.background` so the modal-overlay tree
                // in router.tsx renders the create dialog on top of
                // whatever page the user is on right now, instead of
                // swapping the underlying page to the items list.
                // After a confirmed departure, unmount the editor so a
                // discarded draft cannot reappear under the create dialog.
                guard(
                  () => navigate(addItemHref, { state: { background: location } }),
                  () => navigate(addItemHref)
                )
              }}
              className={cn(
                "w-full justify-start gap-2 group-data-[collapsible=icon]:size-8 group-data-[collapsible=icon]:justify-center group-data-[collapsible=icon]:p-0",
                "aria-disabled:cursor-not-allowed aria-disabled:opacity-50"
              )}
            >
              <Plus aria-hidden="true" className="size-4 shrink-0" />
              <span className="group-data-[collapsible=icon]:hidden">{addItemLabel}</span>
            </Button>
          </div>
        ) : null}
      </SidebarHeader>

      <SidebarContent className="pt-2 group-data-[collapsible=icon]:!overflow-y-auto">
        {showGroupSections ? (
          <SidebarGroup data-testid="sidebar-inventory-group">
            <SidebarGroupLabel>{t("common:nav.groupInventory")}</SidebarGroupLabel>
            <SidebarGroupContent>
              <SidebarMenu>
                {INVENTORY.filter(
                  (e) => !e.section || !isSectionHidden(currentGroup, e.section)
                ).map((e) => (
                  <NavRow
                    key={e.labelKey}
                    entry={e}
                    totals={totals}
                    group={currentGroup}
                    onNavigate={closeMobileSidebar}
                  />
                ))}
              </SidebarMenu>
            </SidebarGroupContent>
          </SidebarGroup>
        ) : null}

        {showGroupSections ? (
          <SidebarGroup data-testid="sidebar-reports-group">
            <SidebarGroupLabel>{t("common:nav.groupReports")}</SidebarGroupLabel>
            <SidebarGroupContent>
              <SidebarMenu>
                {REPORTS.map((e) => (
                  <NavRow
                    key={e.labelKey}
                    entry={e}
                    group={currentGroup}
                    onNavigate={closeMobileSidebar}
                  />
                ))}
              </SidebarMenu>
            </SidebarGroupContent>
          </SidebarGroup>
        ) : null}

        {showGroupSections ? <SidebarSavedViews onNavigate={closeMobileSidebar} /> : null}

        {showGroupSections ? (
          <SidebarGroup data-testid="sidebar-manage-group">
            <SidebarGroupLabel>{t("common:nav.groupManage")}</SidebarGroupLabel>
            <SidebarGroupContent>
              <SidebarMenu>
                {MANAGE.map((e) => (
                  <NavRow
                    key={e.labelKey}
                    entry={e}
                    group={currentGroup}
                    onNavigate={closeMobileSidebar}
                  />
                ))}
              </SidebarMenu>
            </SidebarGroupContent>
          </SidebarGroup>
        ) : null}

        <SidebarGroup>
          <SidebarGroupLabel>{t("common:nav.groupPersonal")}</SidebarGroupLabel>
          <SidebarGroupContent>
            <SidebarMenu>
              {PERSONAL.map((e) => (
                <NavRow
                  key={e.labelKey}
                  entry={e}
                  group={currentGroup}
                  onNavigate={closeMobileSidebar}
                />
              ))}
            </SidebarMenu>
          </SidebarGroupContent>
        </SidebarGroup>
      </SidebarContent>

      <SidebarFooter className="border-t border-sidebar-border">
        <SidebarMenu>
          {/* Help sits in the footer rather than in PERSONAL above because
              it resolves to the same page as Preferences. A NavRow matches on
              pathname alone, so two rows pointing at /settings would light up
              together; here the row is its own control and the highlight
              question does not arise (#1384). */}
          <SidebarMenuItem>
            <SidebarMenuButton asChild tooltip={t("common:nav.help")} data-testid="sidebar-help">
              <Link to={withGroupQuery(SETTINGS_HELP_URL, currentGroup?.slug)}>
                <CircleHelp className="size-4" />
                <span>{t("common:nav.help")}</span>
                {whatsNewUnread ? <WhatsNewUnreadLabel /> : null}
              </Link>
            </SidebarMenuButton>
            {/* Like the inbox count, the dot sits in the badge slot outside
                the link; the link carries its meaning for screen readers. */}
            {whatsNewUnread ? (
              <SidebarMenuBadge aria-hidden="true">
                <WhatsNewDot labelled={false} testId="sidebar-help-unread" />
              </SidebarMenuBadge>
            ) : null}
          </SidebarMenuItem>
          <SidebarMenuItem>
            <DropdownMenu>
              <DropdownMenuTrigger asChild>
                <SidebarMenuButton
                  size="lg"
                  data-testid="user-menu"
                  tooltip={displayName || t("common:shell.account")}
                  className="data-[state=open]:bg-sidebar-accent data-[state=open]:text-sidebar-accent-foreground"
                >
                  <UserAvatar
                    name={user?.name}
                    email={user?.email}
                    src={user?.avatar_url}
                    className="size-8 rounded-full"
                    fallbackClassName="bg-sidebar-primary text-sidebar-primary-foreground text-xs"
                    testId="user-menu-avatar"
                  />
                  <div className="flex flex-col gap-0.5 leading-none min-w-0">
                    <span className="text-sm font-semibold truncate">
                      {displayName || t("common:shell.account")}
                    </span>
                    {user?.email ? (
                      <span className="text-xs text-muted-foreground truncate">{user.email}</span>
                    ) : null}
                  </div>
                  <ChevronsUpDown className="ml-auto size-4 shrink-0 text-muted-foreground" />
                </SidebarMenuButton>
              </DropdownMenuTrigger>
              <DropdownMenuContent
                side="top"
                align="start"
                sideOffset={8}
                className="user-dropdown w-60"
              >
                {user?.email ? (
                  <DropdownMenuLabel className="font-normal text-muted-foreground text-xs px-2 py-1.5">
                    {user.email}
                  </DropdownMenuLabel>
                ) : null}
                <DropdownMenuSeparator />
                <DropdownMenuItem asChild className="gap-2 dropdown-item--profile">
                  {/* Render the Profile entry as an anchor so test selectors
                      like `.user-dropdown a:has-text("Profile")` resolve to a
                      real link; SPA navigation goes through react-router's
                      <Link>. */}
                  <Link
                    to={withGroupQuery("/profile", currentGroup?.slug)}
                    onClick={() => {
                      closeMobileSidebar()
                    }}
                  >
                    <User className="size-4 text-muted-foreground" />
                    {t("common:nav.profile")}
                  </Link>
                </DropdownMenuItem>
                {onRestartTour ? (
                  <DropdownMenuItem
                    className="gap-2 dropdown-item--restart-tour"
                    onSelect={() => {
                      closeMobileSidebar()
                      onRestartTour()
                    }}
                    data-testid="restart-tour"
                  >
                    <Sparkles className="size-4 text-muted-foreground" />
                    {t("common:onboarding.restartMenuItem")}
                  </DropdownMenuItem>
                ) : null}
                <DropdownMenuSeparator />
                <DropdownMenuItem
                  variant="destructive"
                  className="gap-2 dropdown-item--logout"
                  onSelect={() => {
                    closeMobileSidebar()
                    guard(() => void logout())
                  }}
                  data-testid="sign-out"
                >
                  <LogOut className="size-4" />
                  {t("common:shell.signOut")}
                </DropdownMenuItem>
              </DropdownMenuContent>
            </DropdownMenu>
          </SidebarMenuItem>
        </SidebarMenu>
      </SidebarFooter>
      <SidebarRail />
    </Sidebar>
  )
}
