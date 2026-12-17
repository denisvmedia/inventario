import { describe, expect, it } from "vitest"

import { expiringRows, recentlyAdded, warrantyCounts } from "@/features/dashboard/hooks"
import type { Commodity } from "@/features/commodities/api"
import { coveredWarrantyCount, isWarrantyCovered } from "@/features/commodities/constants"

function commodity(over: Partial<Commodity>): Commodity {
  return { id: "c", name: "Item", ...over }
}

function daysFromNow(days: number): string {
  return new Date(Date.now() + days * 24 * 60 * 60 * 1000).toISOString().slice(0, 10)
}

describe("recentlyAdded", () => {
  it("sorts by registered_date desc and slices to the limit", () => {
    const items: Commodity[] = [
      commodity({ id: "old", name: "Old", registered_date: "2024-01-01" }),
      commodity({ id: "new", name: "New", registered_date: "2026-04-01" }),
      commodity({ id: "mid", name: "Mid", registered_date: "2025-06-15" }),
    ]
    const result = recentlyAdded(items, 2)
    expect(result.map((c) => c.id)).toEqual(["new", "mid"])
  })

  it("falls back to last_modified_date when registered_date is missing", () => {
    const items: Commodity[] = [
      commodity({ id: "a", registered_date: "2025-01-01" }),
      commodity({ id: "b", last_modified_date: "2026-04-01" }),
      commodity({ id: "c", registered_date: "2024-01-01" }),
    ]
    expect(recentlyAdded(items, 5).map((c) => c.id)).toEqual(["b", "a", "c"])
  })

  it("treats missing dates as oldest", () => {
    const items: Commodity[] = [
      commodity({ id: "no-date" }),
      commodity({ id: "dated", registered_date: "2025-01-01" }),
    ]
    expect(recentlyAdded(items, 5).map((c) => c.id)).toEqual(["dated", "no-date"])
  })

  it("returns an empty array when given no items", () => {
    expect(recentlyAdded([], 5)).toEqual([])
  })

  it("does not mutate the input array", () => {
    const items: Commodity[] = [
      commodity({ id: "a", registered_date: "2024-01-01" }),
      commodity({ id: "b", registered_date: "2026-01-01" }),
    ]
    const snapshot = items.map((c) => c.id)
    recentlyAdded(items, 5)
    expect(items.map((c) => c.id)).toEqual(snapshot)
  })
})

describe("warrantyCounts", () => {
  it("counts each commodity into the right warranty bucket", () => {
    const items: Commodity[] = [
      commodity({ id: "a", warranty_expires_at: "2099-01-01" }),
      commodity({ id: "b", warranty_expires_at: daysFromNow(30) }),
      commodity({ id: "c", warranty_expires_at: "1999-01-01" }),
      commodity({ id: "d" }),
      commodity({ id: "e", warranty_expires_at: daysFromNow(10) }),
    ]
    expect(warrantyCounts(items)).toEqual({ active: 1, expiring: 2, expired: 1, none: 1 })
  })

  // #3288: one fixed clock so the boundaries do not depend on when the
  // suite runs. Today and the 60th day are still inside the expiring
  // window; the day after it is active; yesterday is expired.
  it("buckets today, tomorrow, the threshold, expired and absent dates", () => {
    const now = new Date("2026-03-10T23:30:00Z")
    const items: Commodity[] = [
      commodity({ id: "today", warranty_expires_at: "2026-03-10" }),
      commodity({ id: "tomorrow", warranty_expires_at: "2026-03-11" }),
      commodity({ id: "day60", warranty_expires_at: "2026-05-09" }),
      commodity({ id: "day61", warranty_expires_at: "2026-05-10" }),
      commodity({ id: "yesterday", warranty_expires_at: "2026-03-09" }),
      commodity({ id: "absent" }),
    ]
    const counts = warrantyCounts(items, now)
    expect(counts).toEqual({ active: 1, expiring: 3, expired: 1, none: 1 })
    // Covered today: everything that has not ended, the expiring ones
    // included. The four buckets still add up to every item once.
    expect(coveredWarrantyCount(counts)).toBe(4)
    expect(Object.values(counts).reduce((a, b) => a + b, 0)).toBe(items.length)
  })

  it("treats active and expiring as covered, expired and none as not", () => {
    expect(isWarrantyCovered("active")).toBe(true)
    expect(isWarrantyCovered("expiring")).toBe(true)
    expect(isWarrantyCovered("expired")).toBe(false)
    expect(isWarrantyCovered("none")).toBe(false)
  })

  it("ignores legacy warranty:YYYY-MM-DD tags — the typed field is the only source", () => {
    // Pre-#1535 rows used a tag for warranty expiry. Migration
    // 1779400000 drained those tags into warranty_expires_at; rows
    // that still carry only the tag (no field) must read as `none`
    // since the dual-source fallback is gone.
    const items: Commodity[] = [
      commodity({ id: "tagged-only", tags: ["warranty:2099-01-01"] }),
      commodity({ id: "field-only", warranty_expires_at: "2099-01-01" }),
    ]
    expect(warrantyCounts(items)).toEqual({ active: 1, expiring: 0, expired: 0, none: 1 })
  })
})

describe("expiringRows", () => {
  it("keeps the server's order and pairs each item with its end date", () => {
    const rows = expiringRows([
      commodity({ id: "soonest", warranty_expires_at: daysFromNow(2) }),
      commodity({ id: "undated" }),
      commodity({ id: "later", warranty_expires_at: daysFromNow(20) }),
    ])
    expect(rows.map((r) => r.commodity.id)).toEqual(["soonest", "later"])
    // The panel's "N days left" pill reads the date.
    expect(rows[0].expiresAt).toBe(daysFromNow(2))
  })
})
