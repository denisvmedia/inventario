import { useLayoutEffect, useRef, useState, type ReactNode, type UIEvent } from "react"
import {
  ChevronDown,
  ChevronRight,
  ChevronsUpDown,
  LogOut,
  Plus,
  SlidersHorizontal,
  Sparkles,
  TriangleAlert,
  User,
} from "lucide-react"
import { Link, useLocation, useNavigate } from "react-router-dom"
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
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from "@/components/ui/collapsible"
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
import { currentPage, focusPageHeadingWhenShown } from "@/components/ui/focus-recovery"
import { cn } from "@/lib/utils"
import { useNavLabel, useNavSectionLabel } from "@/lib/nav-labels"
import { useAuth } from "@/features/auth/AuthContext"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useGroupPermissions } from "@/features/group/roles"
import { useGroupMigrationLock } from "@/features/currency-migration/lock"
import { useNavigationTotals, type NavTotals } from "@/hooks/useNavigationTotals"
import { useWhatsNewUnread } from "@/features/whats-new/hooks"
import { WhatsNewDot, WhatsNewUnreadLabel } from "@/features/whats-new/WhatsNewDot"
import { SidebarSavedViews } from "@/features/saved-views/SidebarSavedViews"
import {
  activeDestinationId,
  NAV_SECTIONS,
  type NavDestinationId,
  type NavSection,
  type NavSectionId,
  type ResolvedDestination,
} from "@/features/navigation/destinations"
import { useNavDestinations } from "@/features/navigation/hooks"

// The rows, their order and the rules that hide them come from
// features/navigation/destinations.ts, which the command palette reads too
// (#3294). Sections that need a group leave the sidebar for a user who has
// none; Personal stays, and its links carry ?g=<slug> when there is a group.
//
// There is deliberately no admin entry here. #1785 moved /admin/* behind
// the back-office auth plane, which is a separate identity with its own
// login at /backoffice/login — a tenant session cannot reach it whatever
// grants it holds. A link from this sidebar would bounce the user to a
// login screen for a plane they may have no account on (#2475).
interface NavRowProps {
  destination: ResolvedDestination
  active: boolean
  totals?: NavTotals
  onNavigate: () => void
}

function NavRow({ destination, active, onNavigate, totals }: NavRowProps) {
  const label = useNavLabel(destination.labelKey)
  const { t } = useTranslation()
  const Icon = destination.icon
  const counts = destination.badge ? totals?.[destination.badge] : undefined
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
      <SidebarMenuButton asChild tooltip={name} isActive={active}>
        <Link
          to={destination.href}
          aria-label={name}
          aria-current={active ? "page" : undefined}
          onClick={onNavigate}
          data-tour={destination.tourKey}
          data-nav-id={destination.id}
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

interface NavSectionGroupProps {
  section: NavSection
  rows: ResolvedDestination[]
  activeId: NavDestinationId | null
  totals: NavTotals
  // A folding section: whether it is open, and how to change that.
  open: boolean
  onOpenChange: (open: boolean) => void
  // The collapsed icon rail has no labels to unfold, so it lists every row.
  rail: boolean
  onNavigate: () => void
  children?: ReactNode
}

function NavSectionGroup({
  section,
  rows,
  activeId,
  totals,
  open,
  onOpenChange,
  rail,
  onNavigate,
  children,
}: NavSectionGroupProps) {
  const label = useNavSectionLabel(section.id)
  // Only the member's own toggle folds the section with motion. A section
  // restored open on load, one that opens for the current page and the
  // rail's open sections change at once. The clipping the motion needs is
  // lifted once the section has opened, so focus rings show in full.
  const [animating, setAnimating] = useState(false)
  const [railSeen, setRailSeen] = useState(rail)
  if (rail !== railSeen) {
    setRailSeen(rail)
    setAnimating(false)
  }
  const menu = (
    <SidebarGroupContent>
      <SidebarMenu>
        {rows.map((d) => (
          <NavRow
            key={d.id}
            destination={d}
            active={d.id === activeId}
            totals={totals}
            onNavigate={onNavigate}
          />
        ))}
      </SidebarMenu>
    </SidebarGroupContent>
  )
  if (!section.collapsible) {
    return (
      <>
        <SidebarGroup data-testid={section.testId}>
          <SidebarGroupLabel>{label}</SidebarGroupLabel>
          {menu}
        </SidebarGroup>
        {children}
      </>
    )
  }
  // The label is the toggle, as in shadcn's collapsible sidebar group. In
  // the rail it is hidden, so it leaves the tab order there too.
  return (
    <Collapsible
      open={rail || open}
      onOpenChange={(next) => {
        setAnimating(true)
        onOpenChange(next)
      }}
      className="group/collapsible"
    >
      <SidebarGroup data-testid={section.testId}>
        <SidebarGroupLabel asChild>
          <CollapsibleTrigger
            className="w-full hover:bg-sidebar-accent hover:text-sidebar-accent-foreground group-data-[collapsible=icon]:invisible"
            data-testid={`${section.testId}-toggle`}
          >
            {label}
            <ChevronRight
              aria-hidden="true"
              className="ml-auto transition-transform duration-200 ease-out group-data-[state=open]/collapsible:rotate-90 motion-reduce:transition-none"
            />
          </CollapsibleTrigger>
        </SidebarGroupLabel>
        {/* The height keyframes come from tw-animate-css and read the
            height Radix measures. Only the end of an opening clears the
            flag: Radix hides a closing section when its animation ends,
            and dropping the animation first would show the rows again for
            a frame. */}
        <CollapsibleContent
          onAnimationEnd={(event) => {
            const content = event.currentTarget
            if (event.target === content && content.dataset.state === "open") {
              setAnimating(false)
            }
          }}
          className={cn(
            animating &&
              "motion-safe:overflow-hidden motion-safe:data-[state=closed]:animate-collapsible-up motion-safe:data-[state=open]:animate-collapsible-down"
          )}
        >
          {menu}
        </CollapsibleContent>
      </SidebarGroup>
      {children}
    </Collapsible>
  )
}

type FoldingSection = Extract<NavSectionId, "catalog" | "group">
type OpenSections = Record<FoldingSection, boolean>

const OPEN_SECTIONS_KEY = "inventario-sidebar-open-sections"

function isFolding(id: NavSectionId | undefined): id is FoldingSection {
  return id === "catalog" || id === "group"
}

function readOpenSections(): OpenSections {
  const closed = { catalog: false, group: false }
  try {
    const stored = JSON.parse(window.localStorage.getItem(OPEN_SECTIONS_KEY) ?? "{}") as unknown
    if (!stored || typeof stored !== "object") return closed
    const s = stored as Partial<Record<string, unknown>>
    return { catalog: s.catalog === true, group: s.group === true }
  } catch {
    return closed
  }
}

// Which folding sections are open. A section the member opens or closes
// stays that way in this browser. The section of the current page opens by
// itself when the page changes, so its row is in sight.
function useOpenSections(activeSection: NavSectionId | undefined, activeId: string | null) {
  const [open, setOpen] = useState<OpenSections>(readOpenSections)
  // Adjusted during render rather than in an effect, so the row is there
  // in the same paint that marks it current.
  const [seen, setSeen] = useState<string | null>(null)
  if (activeId !== seen) {
    setSeen(activeId)
    if (isFolding(activeSection) && !open[activeSection]) {
      setOpen({ ...open, [activeSection]: true })
    }
  }
  function setSectionOpen(id: FoldingSection, value: boolean) {
    setOpen({ ...open, [id]: value })
    // Only the member's own choice is kept: a section that opened for the
    // current page stays as the member last left it.
    try {
      const next = { ...readOpenSections(), [id]: value }
      window.localStorage.setItem(OPEN_SECTIONS_KEY, JSON.stringify(next))
    } catch {
      // Private mode or a full quota: the choice lasts until reload.
    }
  }
  return [open, setSectionOpen] as const
}

type Overflow = "none" | "top" | "bottom" | "both"

// Fades the edge where more rows are hidden, so the scrolling middle part
// shows that it scrolls.
const OVERFLOW_FADE: Record<Overflow, string> = {
  none: "",
  top: "[mask-image:linear-gradient(to_bottom,transparent,black_1.5rem)]",
  bottom: "[mask-image:linear-gradient(to_top,transparent,black_1.5rem)]",
  both: "[mask-image:linear-gradient(to_bottom,transparent,black_1.5rem,black_calc(100%_-_1.5rem),transparent)]",
}

// Keeps a row this far from the faded edges when it is scrolled to.
const REVEAL_MARGIN = 32

function overflowOf(el: HTMLElement): Overflow {
  const top = el.scrollTop > 1
  const bottom = el.scrollTop + el.clientHeight < el.scrollHeight - 1
  return top && bottom ? "both" : top ? "top" : bottom ? "bottom" : "none"
}

// Scrolls the current page's row into the visible part of the list.
function revealCurrent(container: HTMLElement) {
  const row = container.querySelector<HTMLElement>('a[aria-current="page"]')
  if (!row) return
  const box = container.getBoundingClientRect()
  const rect = row.getBoundingClientRect()
  if (rect.top < box.top + REVEAL_MARGIN) {
    container.scrollTop -= box.top + REVEAL_MARGIN - rect.top
  } else if (rect.bottom > box.bottom - REVEAL_MARGIN) {
    container.scrollTop += rect.bottom - (box.bottom - REVEAL_MARGIN)
  }
}

interface NavViewportProps {
  // Changes when another row becomes current or the rail opens or closes.
  // A new query string or a section the member opens leaves the scrolling
  // alone. The drawer mounts the viewport on each opening.
  revealKey: string
  children: ReactNode
}

// The scrolling middle part of the sidebar, between the fixed header and
// footer (#3301). It reveals the current row, fades an edge with hidden
// rows, and offers a More button while rows are hidden below.
function NavViewport({ revealKey, children }: NavViewportProps) {
  const { t } = useTranslation()
  const ref = useRef<HTMLDivElement>(null)
  const innerRef = useRef<HTMLDivElement>(null)
  const [overflow, setOverflow] = useState<Overflow>("none")
  // Keeps the current row in sight while the parts around it load (saved
  // views, the Add item button once the role is known), until the member
  // scrolls the list.
  const following = useRef(true)

  useLayoutEffect(() => {
    const el = ref.current
    const inner = innerRef.current
    if (!el || !inner) return
    // Reports each element once on observing, then on every size change:
    // a window resize, a section that opens, saved views that arrive.
    const observer = new ResizeObserver(() => {
      if (following.current) revealCurrent(el)
      setOverflow(overflowOf(el))
    })
    observer.observe(el)
    observer.observe(inner)
    return () => observer.disconnect()
  }, [])

  useLayoutEffect(() => {
    following.current = true
    if (ref.current) revealCurrent(ref.current)
  }, [revealKey])

  function onScroll(event: UIEvent<HTMLDivElement>) {
    setOverflow(overflowOf(event.currentTarget))
  }

  // A wheel, a touch, a press on the scrollbar, a row or a section label,
  // or a key hands the scrolling to the member.
  function stopFollowing() {
    following.current = false
  }

  function showMore() {
    const el = ref.current
    if (!el) return
    stopFollowing()
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    el.scrollBy({ top: el.clientHeight * 0.8, behavior: reduce ? "auto" : "smooth" })
  }

  return (
    <div className="relative flex min-h-0 flex-1 flex-col">
      <SidebarContent
        ref={ref}
        onScroll={onScroll}
        onWheel={stopFollowing}
        onTouchStart={stopFollowing}
        onPointerDown={stopFollowing}
        onKeyDown={stopFollowing}
        data-overflow={overflow}
        data-testid="sidebar-nav"
        className={cn(
          "scroll-py-8 pt-2 group-data-[collapsible=icon]:!overflow-y-auto",
          OVERFLOW_FADE[overflow]
        )}
      >
        <div ref={innerRef} className="flex flex-col">
          {children}
        </div>
      </SidebarContent>
      {/* For a pointer or a finger. The keyboard reaches every row by Tab,
          and the list scrolls the focused row into view. It sits on the
          faded edge and stays out of the narrow rail, where the fade alone
          shows the overflow. */}
      {overflow === "bottom" || overflow === "both" ? (
        <Button
          type="button"
          variant="outline"
          size="xs"
          tabIndex={-1}
          aria-hidden="true"
          data-testid="sidebar-more"
          onClick={showMore}
          className="absolute bottom-1 left-1/2 -translate-x-1/2 rounded-full bg-sidebar text-muted-foreground group-data-[collapsible=icon]:hidden"
        >
          <ChevronDown aria-hidden="true" />
          {t("common:nav.showMore")}
        </Button>
      ) : null}
    </div>
  )
}

interface AppSidebarProps {
  // Optional callback wired from Shell so the user menu can re-launch the
  // product tour without AppSidebar owning the tour state itself.
  // #1543 / design-audit #1527.
  onRestartTour?: () => void
}

export function AppSidebar({ onRestartTour }: AppSidebarProps = {}) {
  const { isMobile, openMobile, setOpenMobile, state } = useSidebar()
  const { user, logout } = useAuth()
  const { currentGroup } = useCurrentGroup()
  const { canEditContent } = useGroupPermissions()
  const migrationLock = useGroupMigrationLock()
  const navigate = useNavigate()
  const guard = useGuardedAction()
  const location = useLocation()
  const { t } = useTranslation()
  // Help leads to Settings → Help, where the What's new row is, so it
  // carries that row's unread dot (#1386).
  const whatsNewUnread = useWhatsNewUnread()

  // Sections that need a group would be label-only orphans for a user with
  // none (#1886); see showsGroupSections for the loading case.
  const { destinations, showGroupSections } = useNavDestinations()
  const totals = useNavigationTotals()
  const activeId = activeDestinationId(destinations, location.pathname, currentGroup?.slug)
  const activeSection = destinations.find((d) => d.id === activeId)?.placement
  const [openSections, setSectionOpen] = useOpenSections(
    activeSection === "footer" || activeSection === "palette" ? undefined : activeSection,
    activeId
  )
  const rail = state === "collapsed" && !isMobile
  const help = destinations.find((d) => d.id === "help")
  const profile = destinations.find((d) => d.id === "profile")
  const preferences = destinations.find((d) => d.id === "preferences")

  // The page a control in the phone's menu was chosen on, until the menu
  // has closed. A link that opened another page sends the focus to that
  // page's heading, as a command palette result does, not back to the
  // menu button on the page's top bar.
  const chosenOn = useRef<string | null>(null)
  function closeMobileSidebar() {
    if (!isMobile || !openMobile) return
    chosenOn.current = currentPage()
    setOpenMobile(false)
  }
  function onMobileCloseAutoFocus(event: Event) {
    const from = chosenOn.current
    chosenOn.current = null
    if (from === null || currentPage() === from) return
    event.preventDefault()
    focusPageHeadingWhenShown()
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
    <Sidebar collapsible="icon" onMobileCloseAutoFocus={onMobileCloseAutoFocus}>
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
                // Not closeMobileSidebar: the dialog is not another page.
                // It takes the focus itself, and gives it back to the menu
                // button that opened the sidebar (dialog-focus.ts).
                setOpenMobile(false)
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

      <NavViewport revealKey={`${activeId ?? ""}|${rail}`}>
        {NAV_SECTIONS.map((section) => {
          if (section.requiresGroup && !showGroupSections) return null
          return (
            <NavSectionGroup
              key={section.id}
              section={section}
              rows={destinations.filter((d) => d.placement === section.id)}
              activeId={activeId}
              totals={totals}
              open={isFolding(section.id) ? openSections[section.id] : true}
              onOpenChange={(open) => {
                if (isFolding(section.id)) setSectionOpen(section.id, open)
              }}
              rail={rail}
              onNavigate={closeMobileSidebar}
            >
              {/* Saved views are lists of items, used every day. They
                  follow the pending work, ahead of the folded setup, so a
                  long list never pushes that work out of sight. */}
              {section.id === "followUp" ? (
                <SidebarSavedViews onNavigate={closeMobileSidebar} />
              ) : null}
            </NavSectionGroup>
          )
        })}
      </NavViewport>

      <SidebarFooter className="border-t border-sidebar-border">
        <SidebarMenu>
          {/* Help sits in the footer rather than under Personal because
              it resolves to the same page as Preferences. A NavRow matches on
              pathname alone, so two rows pointing at /settings would light up
              together; here the row is its own control and the highlight
              question does not arise (#1384). */}
          {help ? (
            <SidebarMenuItem>
              <SidebarMenuButton asChild tooltip={t("common:nav.help")} data-testid="sidebar-help">
                <Link to={help.href} data-nav-id={help.id} onClick={closeMobileSidebar}>
                  <help.icon className="size-4" />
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
          ) : null}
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
                  <Link to={profile?.href ?? "/profile"} onClick={closeMobileSidebar}>
                    <User className="size-4 text-muted-foreground in-data-[highlighted]:text-current" />
                    {t("common:nav.profile")}
                  </Link>
                </DropdownMenuItem>
                {/* Reachable here as in the design mock, without scrolling
                    the list to the Personal section. */}
                <DropdownMenuItem asChild className="gap-2 dropdown-item--preferences">
                  <Link to={preferences?.href ?? "/settings"} onClick={closeMobileSidebar}>
                    <SlidersHorizontal className="size-4 text-muted-foreground in-data-[highlighted]:text-current" />
                    {t("common:nav.preferences")}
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
                    <Sparkles className="size-4 text-muted-foreground in-data-[highlighted]:text-current" />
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
