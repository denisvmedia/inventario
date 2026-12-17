import { beforeAll, describe, expect, it } from "vitest"
import { render, screen } from "@testing-library/react"

import { DEFAULT_COMMODITY_QUERY } from "@/features/commodities/query"
import { QueryConditions } from "@/features/saved-views/QueryConditions"
import { initI18n } from "@/i18n"

beforeAll(async () => {
  await initI18n({ lng: "en" })
})

describe("<QueryConditions />", () => {
  // #3288: the warranty filter's statuses are disjoint ranges of the end
  // date, so a view's chips name the range rather than "Active".
  it("names each warranty condition as a range of the end date", () => {
    render(
      <QueryConditions
        query={{
          ...DEFAULT_COMMODITY_QUERY,
          warrantyStatuses: ["active", "expiring", "expired", "none"],
        }}
        areaNames={new Map()}
        tagLabel={(slug) => slug}
        sellerNames={new Map()}
        typeLabel={(slug) => slug}
      />
    )
    expect(screen.getByText("Warranty over 60 days")).toBeInTheDocument()
    expect(screen.getByText("Warranty ends within 60 days")).toBeInTheDocument()
    expect(screen.getByText("Warranty expired")).toBeInTheDocument()
    expect(screen.getByText("No warranty end date")).toBeInTheDocument()
  })
})
