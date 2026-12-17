import { useMemo } from "react"

import { useCurrentGroup } from "@/features/group/GroupContext"

import { resolveDestinations, showsGroupSections, type ResolvedDestination } from "./destinations"

export interface NavDestinations {
  // The pages offered in the active group, in sidebar order.
  destinations: ResolvedDestination[]
  // Whether the sidebar keeps its group sections (see showsGroupSections).
  showGroupSections: boolean
}

// The navigation the sidebar and the command palette share (#3294).
export function useNavDestinations(): NavDestinations {
  const { currentGroup, groups } = useCurrentGroup()
  const destinations = useMemo(() => resolveDestinations(currentGroup), [currentGroup])
  return { destinations, showGroupSections: showsGroupSections(groups) }
}
