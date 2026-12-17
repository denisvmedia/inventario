import { describe, expect, it } from "vitest"
import { renderHook } from "@testing-library/react"

import { NAV_DESTINATIONS, NAV_SECTIONS } from "@/features/navigation/destinations"
import { useNavLabel, useNavSectionLabel } from "@/lib/nav-labels"

describe("useNavLabel", () => {
  // Each known key resolves through a per-arm translator call against the
  // common namespace (the en bundle is preloaded by setup.ts).
  const cases: Array<[string, string]> = [
    ["common:nav.reports", "Reports & Analytics"],
    ["common:nav.locations", "Locations"],
    ["common:nav.items", "All Items"],
    ["common:nav.warranties", "Warranties"],
    ["common:nav.tags", "Tags"],
    ["common:nav.customFields", "Custom fields"],
    ["common:nav.files", "Files"],
    ["common:nav.members", "Members"],
    ["common:nav.backup", "Backup"],
    ["common:nav.system", "Group settings"],
    ["common:nav.profile", "Profile"],
    ["common:nav.preferences", "Preferences"],
    ["common:nav.search", "Search"],
    ["common:nav.help", "Help"],
  ]

  it.each(cases)("resolves %s → %s", (key, expected) => {
    const { result } = renderHook(() => useNavLabel(key))
    expect(result.current).toBe(expected)
  })

  // The sidebar and the palette label every destination through the helper.
  it.each(NAV_DESTINATIONS.map((d) => [d.id, d.labelKey]))("labels %s", (_id, key) => {
    const { result } = renderHook(() => useNavLabel(key))
    expect(result.current).not.toBe(key)
  })

  it("falls back to the raw key for unknown values (defensive)", () => {
    const { result } = renderHook(() => useNavLabel("common:nav.does-not-exist"))
    expect(result.current).toBe("common:nav.does-not-exist")
  })
})

describe("useNavSectionLabel", () => {
  it("names every sidebar section", () => {
    const labels = NAV_SECTIONS.map(
      (s) => renderHook(() => useNavSectionLabel(s.id)).result.current
    )
    expect(labels).toEqual(["Inventory", "Follow-up", "Catalog", "Group", "Personal"])
  })
})
