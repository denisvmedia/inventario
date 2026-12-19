import { screen, within } from "@testing-library/react"
import { beforeAll, describe, expect, it } from "vitest"

import { ItemCollection, ItemCollectionRow } from "@/components/items/ItemCollection"
import type { ItemViewMode } from "@/features/commodities/viewMode"
import { initI18n } from "@/i18n"
import { renderWithProviders } from "@/test/render"

beforeAll(async () => {
  await initI18n({ lng: "en" })
})

interface Row {
  id: string
  name: string
  kind: string
  date: string
}

// The same item twice, as on Upcoming: a loan and a reminder of the drill.
const ROWS: Row[] = [
  { id: "loan-1", name: "Drill", kind: "Loan", date: "Nov 23" },
  { id: "rem-1", name: "Drill", kind: "Reminder", date: "Nov 30" },
]

function renderCollection(view: ItemViewMode) {
  return renderWithProviders({
    children: (
      <ItemCollection
        view={view}
        rows={ROWS}
        rowKey={(row) => row.id}
        testId="things"
        label="Things"
        itemHeader="Item"
        columns={[
          { id: "kind", header: "Kind" },
          { id: "date", header: "Date", className: "whitespace-nowrap" },
        ]}
        renderRow={(row) => (
          <ItemCollectionRow
            entry={{
              name: row.name,
              href: `/items/${row.id}`,
              linkTestId: `things-link-${row.id}`,
              subtitle: "Cordless",
              details: [row.kind],
              status: row.date,
              testId: `things-row-${row.id}`,
            }}
            cells={[row.kind, row.date]}
          />
        )}
      />
    ),
  })
}

describe("<ItemCollection />", () => {
  it("puts a column's classes on its header and on each row's cell", () => {
    renderCollection("list")
    const table = screen.getByTestId("things-table")
    expect(within(table).getByRole("columnheader", { name: "Date" })).toHaveClass(
      "whitespace-nowrap"
    )
    expect(within(table).getByRole("columnheader", { name: "Kind" })).not.toHaveClass(
      "whitespace-nowrap"
    )
    const row = screen.getByTestId("things-row-loan-1")
    expect(within(row).getByRole("cell", { name: "Nov 23" })).toHaveClass("whitespace-nowrap")
    expect(within(row).getByRole("cell", { name: "Loan" })).not.toHaveClass("whitespace-nowrap")
  })

  it("shows the subtitle under the name in the table's item cell", () => {
    renderCollection("list")
    const row = screen.getByTestId("things-row-loan-1")
    expect(within(row).getAllByRole("cell")[0]).toHaveTextContent("DrillCordless")
  })

  it.each<ItemViewMode>(["grid", "compact"])(
    "describes each card's link with its facts and status in the %s layout",
    (view) => {
      renderCollection(view)
      expect(screen.getByTestId("things-link-loan-1")).toHaveAccessibleName("Drill")
      expect(screen.getByTestId("things-link-loan-1")).toHaveAccessibleDescription("Loan Nov 23")
      expect(screen.getByTestId("things-link-rem-1")).toHaveAccessibleDescription("Reminder Nov 30")
      // The subtitle belongs to the table; the cards show their facts.
      expect(screen.queryByText("Cordless")).not.toBeInTheDocument()
    }
  )
})
