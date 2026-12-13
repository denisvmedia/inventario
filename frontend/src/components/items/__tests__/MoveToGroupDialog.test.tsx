import { http, HttpResponse } from "msw"
import { beforeEach, describe, expect, it, vi } from "vitest"
import { Route } from "react-router-dom"
import { screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { MoveToGroupDialog, moveToGroupErrorKey } from "@/components/items/MoveToGroupDialog"
import type { Commodity, MoveCommodityToGroupRequest } from "@/features/commodities/api"
import { GroupProvider } from "@/features/group/GroupContext"
import { clearAuth } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { HttpError, __resetHttpForTests } from "@/lib/http"
import { apiUrl, groupHandlers } from "@/test/handlers"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"
import type { Schema } from "@/types"

const groups: Schema<"models.LocationGroup">[] = [
  { id: "g1", slug: "home", name: "Home", group_currency: "CZK", status: "active" },
  { id: "g2", slug: "flat", name: "Flat", group_currency: "CZK", status: "active" },
  { id: "g3", slug: "vienna", name: "Vienna", group_currency: "EUR", status: "active" },
  { id: "g4", slug: "old", name: "Old", group_currency: "CZK", status: "pending_deletion" },
]

const item = {
  id: "c1",
  name: "Washing machine",
  short_name: "Washer",
  original_price: 12000,
  original_price_currency: "CZK",
} as Commodity

function placesIn(slug: string) {
  return [
    http.get(apiUrl(`/g/${slug}/locations`), () =>
      HttpResponse.json({
        data: [{ id: "l1", type: "locations", attributes: { id: "l1", name: `${slug} house` } }],
        meta: { locations: 1 },
      })
    ),
    http.get(apiUrl(`/g/${slug}/areas`), () =>
      HttpResponse.json({
        data: [
          { id: "a1", type: "areas", attributes: { id: "a1", name: "Kitchen", location_id: "l1" } },
        ],
        meta: { areas: 1 },
      })
    ),
  ]
}

function renderDialog(props: { item?: Commodity; count?: number }) {
  const onSubmit = vi.fn<(req: MoveCommodityToGroupRequest) => Promise<void>>(async () => {})
  renderWithProviders({
    initialPath: "/g/home/commodities",
    routes: (
      <Route
        path="/g/:groupSlug/commodities"
        element={
          <GroupProvider>
            <MoveToGroupDialog open onOpenChange={() => {}} onSubmit={onSubmit} {...props} />
          </GroupProvider>
        }
      />
    ),
  })
  return { onSubmit }
}

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
  server.use(...groupHandlers.list(groups), ...placesIn("flat"), ...placesIn("vienna"))
})

describe("<MoveToGroupDialog />", () => {
  it("offers the other active groups and the areas of the chosen one", async () => {
    const user = userEvent.setup()
    const { onSubmit } = renderDialog({ item })

    const target = await screen.findByTestId("move-to-group-target")
    await waitFor(() =>
      expect(Array.from((target as HTMLSelectElement).options).map((o) => o.text)).toEqual([
        "Choose a group",
        "Flat",
        "Vienna",
      ])
    )
    expect(screen.getByTestId("move-to-group-confirm")).toBeDisabled()

    await user.selectOptions(target, "flat")
    const area = await screen.findByTestId("move-to-group-area")
    await waitFor(() =>
      expect(screen.getByRole("option", { name: "flat house / Kitchen" })).toBeInTheDocument()
    )
    await user.selectOptions(area, "a1")
    // Same currency: no prices to ask.
    expect(screen.queryByTestId("move-to-group-prices")).not.toBeInTheDocument()

    await user.click(screen.getByTestId("move-to-group-confirm"))
    expect(onSubmit).toHaveBeenCalledWith({
      targetGroup: "flat",
      areaId: "a1",
      expectedCurrency: "CZK",
    })
  })

  it("asks one item's values in the currency of the target group", async () => {
    const user = userEvent.setup()
    const { onSubmit } = renderDialog({ item })

    await user.selectOptions(await screen.findByTestId("move-to-group-target"), "vienna")
    expect(await screen.findByTestId("move-to-group-prices")).toBeInTheDocument()
    expect(screen.getByLabelText("Purchase price in EUR")).toBeInTheDocument()

    await user.type(screen.getByLabelText("Current value in EUR"), "12,5")
    expect(await screen.findByTestId("move-to-group-current-error")).toBeInTheDocument()
    expect(screen.getByLabelText("Current value in EUR")).toHaveAttribute("aria-invalid", "true")
    expect(screen.getByTestId("move-to-group-confirm")).toBeDisabled()

    await user.clear(screen.getByLabelText("Current value in EUR"))
    await user.type(screen.getByLabelText("Current value in EUR"), "300")
    await user.type(screen.getByLabelText("Purchase price in EUR"), "480.50")
    await user.click(screen.getByTestId("move-to-group-confirm"))
    expect(onSubmit).toHaveBeenCalledWith({
      targetGroup: "vienna",
      areaId: "",
      expectedCurrency: "EUR",
      prices: { convertedOriginalPrice: "480.50", currentPrice: "300" },
    })
  }, 20_000)

  it("warns that several items lose their values in another currency", async () => {
    const user = userEvent.setup()
    const { onSubmit } = renderDialog({ count: 3 })

    expect(await screen.findByText("Move 3 items to another group")).toBeInTheDocument()
    await user.selectOptions(await screen.findByTestId("move-to-group-target"), "vienna")
    expect(await screen.findByTestId("move-to-group-currency-many")).toBeInTheDocument()
    expect(screen.queryByTestId("move-to-group-prices")).not.toBeInTheDocument()
    await user.click(screen.getByTestId("move-to-group-confirm"))
    expect(onSubmit).toHaveBeenCalledWith({
      targetGroup: "vienna",
      areaId: "",
      expectedCurrency: "EUR",
    })
  })
})

describe("moveToGroupErrorKey", () => {
  const httpError = (status: number, code?: string) =>
    new HttpError("x", status, "/x", { errors: code ? [{ code }] : [{ detail: "bad" }] })

  it.each([
    [httpError(409, "group_move.lent_out"), "commodities:moveToGroup.errors.lentOut"],
    [
      httpError(403, "group_move.target_forbidden"),
      "commodities:moveToGroup.errors.targetForbidden",
    ],
    [httpError(423, "currency_migration.locked"), "commodities:moveToGroup.errors.migrating"],
    [httpError(422), "commodities:moveToGroup.errors.invalid"],
    [new Error("boom"), "commodities:moveToGroup.errors.failed"],
  ])("maps %s", (err, key) => {
    expect(moveToGroupErrorKey(err)).toBe(key)
  })
})
