import { describe, expect, it } from "vitest"

import {
  coveredWarrantyCount,
  isWarrantyCovered,
  recentExpiredStart,
  warrantyStatus,
  type CommodityWarrantyStatus,
} from "@/features/commodities/constants"

function daysFromNow(days: number): string {
  return new Date(Date.now() + days * 24 * 60 * 60 * 1000).toISOString().slice(0, 10)
}

describe("warrantyStatus", () => {
  it("puts each end date in its bucket", () => {
    expect(warrantyStatus({ warranty_expires_at: "2099-01-01" })).toBe("active")
    expect(warrantyStatus({ warranty_expires_at: daysFromNow(30) })).toBe("expiring")
    expect(warrantyStatus({ warranty_expires_at: daysFromNow(10) })).toBe("expiring")
    expect(warrantyStatus({ warranty_expires_at: "1999-01-01" })).toBe("expired")
    expect(warrantyStatus({})).toBe("none")
  })

  // #3288: one fixed clock so the boundaries do not depend on when the
  // suite runs. Today and the 60th day are still inside the expiring
  // window; the day after it is active; yesterday is expired. The clock is
  // late in the UTC day, as on the server, which buckets by the UTC day.
  it("buckets today, tomorrow, the threshold, expired and absent dates", () => {
    const now = new Date("2026-03-10T23:30:00Z")
    const cases: [string | undefined, CommodityWarrantyStatus][] = [
      ["2026-03-10", "expiring"],
      ["2026-03-11", "expiring"],
      ["2026-05-09", "expiring"],
      ["2026-05-10", "active"],
      ["2026-03-09", "expired"],
      [undefined, "none"],
    ]
    for (const [date, want] of cases) {
      expect(warrantyStatus({ warranty_expires_at: date }, now), String(date)).toBe(want)
    }
  })

  it("treats active and expiring as covered, expired and none as not", () => {
    expect(isWarrantyCovered("active")).toBe(true)
    expect(isWarrantyCovered("expiring")).toBe(true)
    expect(isWarrantyCovered("expired")).toBe(false)
    expect(isWarrantyCovered("none")).toBe(false)
    // Covered today: everything that has not ended, the expiring ones
    // included.
    expect(coveredWarrantyCount({ active: 1, expiring: 3, expired: 1, none: 1 })).toBe(4)
  })
})

describe("recentExpiredStart", () => {
  // The window starts 90 UTC days before today, late in the UTC day or not,
  // and across a month and a year boundary.
  it("counts 90 days back from the UTC day", () => {
    expect(recentExpiredStart(Date.parse("2026-03-10T23:30:00Z"))).toBe("2025-12-10")
    expect(recentExpiredStart(Date.parse("2026-03-10T00:00:00Z"))).toBe("2025-12-10")
    expect(recentExpiredStart(Date.parse("2026-12-19T12:00:00Z"))).toBe("2026-09-20")
  })
})
