import {
  BellRing,
  CalendarClock,
  CircleHelp,
  FileBarChart,
  FolderOpen,
  HandCoins,
  HardDriveDownload,
  Inbox,
  ListPlus,
  MapPin,
  Package,
  Search,
  Settings,
  Shapes,
  ShieldCheck,
  SlidersHorizontal,
  Store,
  Tag,
  Trash2,
  User,
  Users,
  Wrench,
  type LucideIcon,
} from "lucide-react"
import { matchPath } from "react-router-dom"

import type { LocationGroup } from "@/features/group/api"
import { isSectionHidden, type GroupSection } from "@/features/group/sections"
import { withGroupQuery } from "@/lib/group-aware-url"
import { SETTINGS_HELP_URL } from "@/lib/settings-url"

// The pages a member can go to from the sidebar and from the command
// palette. Both read this list and `resolveDestinations`, so a page, its
// order and the rules that hide it are written once (#3294).

// The sidebar sections, top to bottom. Everyday records with their overview
// and the work to follow up come first; catalog setup and group
// administration fold away (#3301).
export type NavSectionId = "inventory" | "followUp" | "catalog" | "group" | "personal"

export interface NavSection {
  id: NavSectionId
  // Needs an active group. The sidebar leaves such a section out for a user
  // who belongs to no group.
  requiresGroup: boolean
  // Folds behind its label. Closed until opened, or until the current page
  // is one of its rows.
  collapsible: boolean
  testId: string
}

export const NAV_SECTIONS: readonly NavSection[] = [
  { id: "inventory", requiresGroup: true, collapsible: false, testId: "sidebar-inventory-group" },
  { id: "followUp", requiresGroup: true, collapsible: false, testId: "sidebar-followup-group" },
  { id: "catalog", requiresGroup: true, collapsible: true, testId: "sidebar-catalog-group" },
  { id: "group", requiresGroup: true, collapsible: true, testId: "sidebar-manage-group" },
  { id: "personal", requiresGroup: false, collapsible: false, testId: "sidebar-personal-group" },
]

export type NavDestinationId =
  | "items"
  | "locations"
  | "files"
  | "inbox"
  | "upcoming"
  | "warranties"
  | "maintenance"
  | "lent"
  | "inService"
  | "reports"
  | "tags"
  | "sellers"
  | "itemTypes"
  | "customFields"
  | "members"
  | "backup"
  | "groupSettings"
  | "trash"
  | "profile"
  | "preferences"
  | "search"
  | "help"

export type NavBadge = "inbox" | "warranties" | "loans" | "services"

export interface NavDestination {
  id: NavDestinationId
  // Full translation key, resolved by useNavLabel (src/lib/nav-labels.ts).
  labelKey: string
  icon: LucideIcon
  // A sidebar section; "footer" for Help, which sits under the scrolling
  // part; "palette" for a page only the command palette offers.
  placement: NavSectionId | "footer" | "palette"
  // The path in the given group, or null when the page needs a group and
  // there is none.
  to: (group: LocationGroup | null) => string | null
  // The hideable group section the page belongs to (#1607).
  groupSection?: GroupSection
  // The count the sidebar shows next to the row.
  badge?: NavBadge
  // The OnboardingTour step that points at the sidebar row (#1543).
  tourKey?: string
}

function inGroup(path: string) {
  return (g: LocationGroup | null) => (g?.slug ? `/g/${encodeURIComponent(g.slug)}/${path}` : null)
}

export const NAV_DESTINATIONS: readonly NavDestination[] = [
  {
    id: "items",
    labelKey: "common:nav.items",
    icon: Package,
    placement: "inventory",
    to: inGroup("commodities"),
    tourKey: "nav-items",
  },
  {
    id: "locations",
    labelKey: "common:nav.locations",
    icon: MapPin,
    placement: "inventory",
    to: inGroup("locations"),
    tourKey: "nav-locations",
  },
  {
    id: "files",
    labelKey: "common:nav.files",
    icon: FolderOpen,
    placement: "inventory",
    to: inGroup("files"),
    tourKey: "nav-files",
  },
  {
    id: "reports",
    labelKey: "common:nav.reports",
    icon: FileBarChart,
    placement: "inventory",
    to: inGroup("reports"),
    tourKey: "nav-reports",
  },
  {
    id: "inbox",
    labelKey: "common:nav.inbox",
    icon: Inbox,
    placement: "followUp",
    to: inGroup("inbox"),
    badge: "inbox",
  },
  {
    id: "upcoming",
    labelKey: "common:nav.upcoming",
    icon: BellRing,
    placement: "followUp",
    to: inGroup("upcoming"),
    groupSection: "upcoming",
  },
  {
    id: "warranties",
    labelKey: "common:nav.warranties",
    icon: ShieldCheck,
    placement: "followUp",
    to: inGroup("warranties"),
    groupSection: "warranties",
    badge: "warranties",
    tourKey: "nav-warranties",
  },
  {
    id: "maintenance",
    labelKey: "common:nav.maintenance",
    icon: CalendarClock,
    placement: "followUp",
    to: inGroup("maintenance"),
    groupSection: "maintenance",
  },
  {
    id: "lent",
    labelKey: "common:nav.lent",
    icon: HandCoins,
    placement: "followUp",
    to: inGroup("lent"),
    groupSection: "loans",
    badge: "loans",
  },
  {
    id: "inService",
    labelKey: "common:nav.inService",
    icon: Wrench,
    placement: "followUp",
    to: inGroup("in-service"),
    groupSection: "maintenance",
    badge: "services",
  },
  { id: "tags", labelKey: "common:nav.tags", icon: Tag, placement: "catalog", to: inGroup("tags") },
  {
    id: "sellers",
    labelKey: "common:nav.sellers",
    icon: Store,
    placement: "catalog",
    to: inGroup("sellers"),
  },
  {
    id: "itemTypes",
    labelKey: "common:nav.itemTypes",
    icon: Shapes,
    placement: "catalog",
    to: inGroup("item-types"),
  },
  {
    id: "customFields",
    labelKey: "common:nav.customFields",
    icon: ListPlus,
    placement: "catalog",
    to: inGroup("custom-fields"),
  },
  {
    id: "members",
    labelKey: "common:nav.members",
    icon: Users,
    placement: "group",
    to: inGroup("members"),
  },
  {
    id: "backup",
    labelKey: "common:nav.backup",
    icon: HardDriveDownload,
    placement: "group",
    to: inGroup("exports"),
  },
  {
    // GroupSettingsPage resolves the group from the id in its path.
    id: "groupSettings",
    labelKey: "common:nav.system",
    icon: Settings,
    placement: "group",
    to: (g) => (g?.id ? `/groups/${encodeURIComponent(g.id)}/settings` : null),
  },
  {
    // Deleted items and files wait here until restored or purged.
    id: "trash",
    labelKey: "common:nav.trash",
    icon: Trash2,
    placement: "group",
    to: inGroup("trash"),
  },
  // Personal pages need no group. With one, ?g= keeps it active, so the
  // rest of the navigation stays in place.
  {
    id: "profile",
    labelKey: "common:nav.profile",
    icon: User,
    placement: "personal",
    to: (g) => withGroupQuery("/profile", g?.slug),
  },
  {
    id: "preferences",
    labelKey: "common:nav.preferences",
    icon: SlidersHorizontal,
    placement: "personal",
    to: (g) => withGroupQuery("/settings", g?.slug),
  },
  {
    id: "search",
    labelKey: "common:nav.search",
    icon: Search,
    placement: "palette",
    to: inGroup("search"),
  },
  {
    // Help opens the help section of Preferences. It sits in the sidebar
    // footer: a row in the list would light up together with Preferences.
    id: "help",
    labelKey: "common:nav.help",
    icon: CircleHelp,
    placement: "footer",
    to: (g) => withGroupQuery(SETTINGS_HELP_URL, g?.slug),
  },
]

export interface ResolvedDestination extends NavDestination {
  href: string
}

// The destinations offered in the given group, in sidebar order: those that
// resolve to a path, minus the ones in a section the group hides. The
// sidebar and the command palette both list exactly these.
export function resolveDestinations(group: LocationGroup | null): ResolvedDestination[] {
  const out: ResolvedDestination[] = []
  for (const destination of NAV_DESTINATIONS) {
    if (destination.groupSection && isSectionHidden(group, destination.groupSection)) continue
    const href = destination.to(group)
    if (href) out.push({ ...destination, href })
  }
  return out
}

// Whether the sidebar keeps the group sections. A user with no group has
// none to show. While the group list loads they stay, so the first paint
// does not flash them off and on (#1886).
export function showsGroupSections(groups: readonly LocationGroup[] | undefined): boolean {
  return groups === undefined || groups.length > 0
}

// The sidebar row the current page belongs to. A page under a group page's
// path (a location, a new export) keeps its row, and area pages keep
// Locations. Help is left out: it shares its path with Preferences.
export function activeDestinationId(
  destinations: readonly ResolvedDestination[],
  pathname: string,
  groupSlug: string | null | undefined
): NavDestinationId | null {
  const area = matchPath("/g/:groupSlug/areas/*", pathname)
  for (const destination of destinations) {
    if (destination.placement === "footer" || destination.placement === "palette") continue
    const path = destination.href.split("?")[0]!
    const segments = path.split("/").filter(Boolean)
    const pattern = segments[0] === "g" && segments.length >= 3 ? `${path}/*` : path
    if (matchPath(pattern, pathname)) return destination.id
    if (destination.id === "locations" && area && area.params.groupSlug === groupSlug) {
      return destination.id
    }
  }
  return null
}
