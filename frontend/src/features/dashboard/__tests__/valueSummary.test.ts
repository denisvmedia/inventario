import { describe, expect, it } from "vitest"

import { formatValueStat, type ValueCoverage } from "@/features/dashboard/valueSummary"

function coverage(over: Partial<ValueCoverage>): ValueCoverage {
  return {
    totalValue: 0,
    valuedCount: 1,
    unvaluedCount: 0,
    draftCount: 0,
    inactiveCount: 0,
    ...over,
  }
}

describe("formatValueStat", () => {
  it("drops the cents of a total", () => {
    expect(formatValueStat(coverage({ totalValue: 321_249.3 }), "USD")).toBe("$321,249")
  })

  it("switches to K/M/B notation from 1e7", () => {
    expect(formatValueStat(coverage({ totalValue: 12_345_678 }), "USD")).toBe("$12.3M")
  })

  it("shows a known zero as 0", () => {
    expect(formatValueStat(coverage({ totalValue: 0 }), "USD")).toBe("$0")
  })

  it("shows a dash when no item has a known value", () => {
    expect(formatValueStat(coverage({ valuedCount: 0, unvaluedCount: 2 }), "USD")).toBe("—")
  })
})
