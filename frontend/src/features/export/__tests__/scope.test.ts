import { describe, expect, it } from "vitest"

import {
  defaultDescriptionExample,
  includesDraftsAndStandaloneFiles,
} from "@/features/export/scope"

describe("defaultDescriptionExample", () => {
  const now = new Date("2026-12-17T08:07:59Z")

  it("names the group, the scope and the UTC minute like the server", () => {
    expect(defaultDescriptionExample("Family", "full_database", now)).toBe(
      "Backup · Family · Full group backup · 2026-12-17 08:07 UTC"
    )
    expect(defaultDescriptionExample(" Cottage ", "selected_items", now)).toBe(
      "Backup · Cottage · Selected items · 2026-12-17 08:07 UTC"
    )
  })

  it("leaves the group out when it has no name", () => {
    expect(defaultDescriptionExample("", "full_database", now)).toBe(
      "Backup · Full group backup · 2026-12-17 08:07 UTC"
    )
  })
})

describe("includesDraftsAndStandaloneFiles", () => {
  it("is true for a full group backup only", () => {
    expect(includesDraftsAndStandaloneFiles("full_database")).toBe(true)
    expect(includesDraftsAndStandaloneFiles("selected_items")).toBe(false)
  })
})
