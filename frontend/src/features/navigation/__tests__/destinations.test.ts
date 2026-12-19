import { describe, expect, it } from "vitest"

import type { GroupSection, LocationGroup } from "@/features/group/api"
import {
  activeDestinationId,
  resolveDestinations,
  showsGroupSections,
} from "@/features/navigation/destinations"
import { namesPage, pageMatchScore } from "@/features/navigation/match"

function group(hidden: GroupSection[] = []): LocationGroup {
  return {
    id: "g1",
    slug: "household",
    name: "Household",
    hidden_sections: hidden,
  } as LocationGroup
}

describe("resolveDestinations", () => {
  it("offers every page of a group in sidebar order, then Search and Help", () => {
    const list = resolveDestinations(group())
    expect(list.map((d) => d.id)).toEqual([
      "items",
      "locations",
      "files",
      "reports",
      "inbox",
      "upcoming",
      "warranties",
      "maintenance",
      "lent",
      "inService",
      "tags",
      "sellers",
      "itemTypes",
      "customFields",
      "members",
      "backup",
      "groupSettings",
      "trash",
      "profile",
      "preferences",
      "search",
      "help",
    ])
    const href = Object.fromEntries(list.map((d) => [d.id, d.href]))
    expect(href.files).toBe("/g/household/files")
    expect(href.inService).toBe("/g/household/in-service")
    expect(href.groupSettings).toBe("/groups/g1/settings")
    expect(href.preferences).toBe("/settings?g=household")
    expect(href.help).toBe("/settings?section=help&g=household")
  })

  it("leaves out the pages of the sections the group hides", () => {
    const ids = resolveDestinations(group(["warranties", "maintenance", "loans", "upcoming"])).map(
      (d) => d.id
    )
    for (const id of ["upcoming", "warranties", "maintenance", "lent", "inService"]) {
      expect(ids).not.toContain(id)
    }
    expect(ids).toContain("inbox")
    expect(ids).toContain("reports")
  })

  it("offers only the personal pages and Help without a group", () => {
    expect(resolveDestinations(null).map((d) => [d.id, d.href])).toEqual([
      ["profile", "/profile"],
      ["preferences", "/settings"],
      ["help", "/settings?section=help"],
    ])
  })
})

describe("showsGroupSections", () => {
  it("keeps the group sections while the groups load and for a member", () => {
    expect(showsGroupSections(undefined)).toBe(true)
    expect(showsGroupSections([group()])).toBe(true)
    expect(showsGroupSections([])).toBe(false)
  })
})

describe("activeDestinationId", () => {
  const list = resolveDestinations(group())
  it.each([
    ["/g/household/commodities", "items"],
    ["/g/household/commodities/c1", "items"],
    ["/g/household/locations/l1/edit", "locations"],
    ["/g/household/areas/a1", "locations"],
    ["/g/household/files/f1", "files"],
    ["/g/household/reports", "reports"],
    ["/g/household/reports/analytics", "reports"],
    ["/g/household/reports/insurance", "reports"],
    ["/g/household/exports/new", "backup"],
    ["/groups/g1/settings", "groupSettings"],
    ["/settings", "preferences"],
    ["/profile", "profile"],
  ])("marks %s as %s", (path, id) => {
    expect(activeDestinationId(list, path, "household")).toBe(id)
  })

  it("marks no row for a page outside the sidebar", () => {
    expect(activeDestinationId(list, "/g/household/search", "household")).toBeNull()
    expect(activeDestinationId(list, "/g/office/areas/a1", "household")).toBeNull()
  })
})

describe("page matching in the command palette", () => {
  it.each([
    ["Lent out", "lent"],
    ["Lent out", "out"],
    ["Lent out", "LENT OUT"],
    ["In service", "service"],
    ["Reports & Analytics", "analytics"],
    ["Záruky", "zaruky"],
    ["Отчёты и аналитика", "отчеты"],
  ])("%s is named by %s", (label, query) => {
    expect(namesPage(label, query)).toBe(true)
    expect(pageMatchScore(label, query)).toBeGreaterThan(1)
  })

  it("keeps a looser match below the search results", () => {
    expect(namesPage("Maintenance", "mtn")).toBe(false)
    const score = pageMatchScore("Maintenance", "mtn")
    expect(score).toBeGreaterThan(0)
    expect(score).toBeLessThan(1)
    expect(pageMatchScore("Maintenance", "lamp")).toBe(0)
  })
})
