import { useState } from "react"
import { Building2, Check, ChevronsUpDown, Plus, Settings } from "lucide-react"
import { useNavigate, useParams } from "react-router-dom"
import { useTranslation } from "react-i18next"

import { useGuardedAction } from "@/hooks/HistoryGuardContext"
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu"
import { SidebarMenu, SidebarMenuButton, SidebarMenuItem } from "@/components/ui/sidebar"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useSwitchGroup } from "@/features/group/useSwitchGroup"
import { withGroupQuery } from "@/lib/group-aware-url"

// GroupSelector shows the currently-active LocationGroup in the sidebar
// header and lets the user switch groups. Switching goes through
// useSwitchGroup, the handler the top bar switcher uses too: it navigates to
// /g/{newSlug}/, the URL-as-source-of-truth contract from #1404, and saves
// the group as the user's default_group_id (#1300).
//
// "Create new group" routes to /groups/new, the existing onboarding/empty
// state.
export function GroupSelector() {
  const { groups, currentGroup } = useCurrentGroup()
  const navigate = useNavigate()
  const guard = useGuardedAction()
  const params = useParams<{ groupSlug?: string }>()
  const { t } = useTranslation()
  const switchGroup = useSwitchGroup()
  const [open, setOpen] = useState(false)

  const activeSlug = currentGroup?.slug ?? params.groupSlug ?? null

  // Subtitle prefers a per-active-group member count over the (less
  // informative) total-group count from the mock's LocationGroupSwitcher
  // pattern. The count rides on the /groups payload itself (#1650), so
  // the always-mounted sidebar no longer fetches the full members list
  // per group switch — `useMembers` stays scoped to surfaces that need
  // the actual list (Members page, Group Settings membership panel).
  const memberCount = currentGroup?.members_count

  // Absent groups data → render nothing rather than a flicker. The shell's
  // ProtectedRoute keeps the user on the boot fallback while groups load
  // for the first time, so this branch is rarely hit in practice.
  if (!groups) return null

  return (
    <SidebarMenu>
      <SidebarMenuItem>
        <DropdownMenu open={open} onOpenChange={setOpen}>
          <DropdownMenuTrigger asChild>
            {/* Named by the group it shows, then the action: the name has to
                contain the visible text (WCAG 2.5.3, label in name). */}
            <SidebarMenuButton
              size="lg"
              className="group-selector data-[state=open]:bg-sidebar-accent data-[state=open]:text-sidebar-accent-foreground"
            >
              <div className="flex size-8 items-center justify-center rounded-lg bg-primary text-primary-foreground shrink-0">
                <Building2 className="size-4" />
              </div>
              <div className="flex flex-col gap-0.5 leading-none min-w-0">
                <span className="font-semibold text-sm truncate">
                  {currentGroup?.name ?? t("common:shell.noActiveGroup")}
                </span>
                <span className="text-xs text-muted-foreground truncate">
                  {currentGroup && memberCount !== undefined
                    ? t("common:shell.memberCount", { count: memberCount })
                    : t("common:shell.groupCount", { count: groups.length })}
                </span>
              </div>
              <span className="sr-only">{t("common:shell.switchGroup")}</span>
              <ChevronsUpDown className="ml-auto size-4 shrink-0 text-muted-foreground" />
            </SidebarMenuButton>
          </DropdownMenuTrigger>
          <DropdownMenuContent
            className="w-[--radix-dropdown-menu-trigger-width] min-w-56"
            align="start"
            side="bottom"
            sideOffset={4}
          >
            {groups.map((group) => (
              <DropdownMenuItem
                key={group.id}
                onSelect={() => {
                  setOpen(false)
                  switchGroup(group)
                }}
                className="gap-2 p-2"
              >
                <div className="flex size-6 items-center justify-center rounded-md bg-primary/10 shrink-0">
                  <Building2 className="size-3.5 text-primary in-data-[highlighted]:text-current" />
                </div>
                {/* TODO(#1647): description subtitle (mock parity with
                    design-mocks/.../LocationGroupSwitcher.tsx) once BE lands
                    `description` on LocationGroup. */}
                <div className="flex-1 min-w-0">
                  <p className="text-sm font-medium truncate">{group.name}</p>
                </div>
                {group.slug === activeSlug ? (
                  <Check className="size-4 shrink-0 text-primary in-data-[highlighted]:text-current" />
                ) : null}
              </DropdownMenuItem>
            ))}
            <DropdownMenuSeparator />
            {currentGroup?.id ? (
              // Opens a page after the unsaved-changes guard, so it shows the
              // hand of a link while staying a plain menu item.
              <DropdownMenuItem
                className="cursor-pointer gap-2 p-2 text-muted-foreground"
                data-testid="group-selector-settings"
                onSelect={() => {
                  setOpen(false)
                  // The :id in the path is enough to resolve the group
                  // (GroupContext.idFromPath fallback), so no ?g= here.
                  guard(() => navigate(`/groups/${encodeURIComponent(currentGroup.id!)}/settings`))
                }}
              >
                <div className="flex size-6 items-center justify-center rounded-md border border-dashed border-border">
                  <Settings className="size-3.5" />
                </div>
                <span className="text-sm">{t("common:shell.groupSettings")}</span>
              </DropdownMenuItem>
            ) : null}
            <DropdownMenuItem
              className="cursor-pointer gap-2 p-2 text-muted-foreground"
              onSelect={() => {
                setOpen(false)
                // /groups/new is path-clean; pin the active group as
                // ?g= so the sidebar keeps its inventory rows while the
                // user fills out the create-group form.
                guard(() => navigate(withGroupQuery("/groups/new", currentGroup?.slug)))
              }}
            >
              <div className="flex size-6 items-center justify-center rounded-md border border-dashed border-border">
                <Plus className="size-3.5" />
              </div>
              <span className="text-sm">{t("common:shell.createGroup")}</span>
            </DropdownMenuItem>
          </DropdownMenuContent>
        </DropdownMenu>
      </SidebarMenuItem>
    </SidebarMenu>
  )
}
