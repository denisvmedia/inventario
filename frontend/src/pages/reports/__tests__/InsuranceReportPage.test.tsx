import { QueryClient, QueryClientProvider } from "@tanstack/react-query"
import { render, screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { MemoryRouter, Route, Routes } from "react-router-dom"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"

import { InsuranceReportPage } from "@/pages/reports/InsuranceReportPage"
import { useAreas } from "@/features/areas/hooks"
import { useAllCommodities, useCommodity } from "@/features/commodities/hooks"
import { useFiles } from "@/features/files/hooks"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useLocations } from "@/features/locations/hooks"
import { useSellers } from "@/features/sellers/hooks"

// The report page reads from a handful of feature hooks; mock them all so
// the test drives pure presentation off fixtures (mirrors the
// CommodityDetailPage test harness). The selector list + location
// filtering/totals source is `useAllCommodities` (the paging hook that
// works around the list endpoint's per_page=100 cap, #1370 review).
vi.mock("@/features/commodities/hooks", () => ({
  useAllCommodities: vi.fn(),
  useCommodity: vi.fn(),
}))
vi.mock("@/features/areas/hooks", () => ({ useAreas: vi.fn() }))
vi.mock("@/features/locations/hooks", () => ({ useLocations: vi.fn() }))
vi.mock("@/features/files/hooks", () => ({ useFiles: vi.fn() }))
vi.mock("@/features/sellers/hooks", () => ({ useSellers: vi.fn() }))
vi.mock("@/features/group/GroupContext", async () => {
  const actual = await vi.importActual<object>("@/features/group/GroupContext")
  return { ...actual, useCurrentGroup: vi.fn() }
})

const mockUseAllCommodities = vi.mocked(useAllCommodities)
const mockUseCommodity = vi.mocked(useCommodity)
const mockUseAreas = vi.mocked(useAreas)
const mockUseLocations = vi.mocked(useLocations)
const mockUseFiles = vi.mocked(useFiles)
const mockUseSellers = vi.mocked(useSellers)
const mockUseCurrentGroup = vi.mocked(useCurrentGroup)

const baseGroup = {
  id: "g1",
  slug: "test-group",
  name: "Test Group",
  group_currency: "USD",
}

function renderPage(search: string) {
  const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={queryClient}>
      <MemoryRouter initialEntries={[`/g/test-group/reports/insurance${search}`]}>
        <Routes>
          <Route path="/g/:groupSlug/reports/insurance" element={<InsuranceReportPage />} />
        </Routes>
      </MemoryRouter>
    </QueryClientProvider>
  )
}

const itemC1 = {
  id: "c1",
  name: "Espresso Machine",
  short_name: "Gaggia",
  type: "electronics",
  serial_number: "SN-12345",
  purchase_date: "2023-06-15",
  original_price: 700,
  original_price_currency: "USD",
  converted_original_price: 700,
  current_price: 650,
  warranty_expires_at: "2026-06-15",
  warranty_notes: "Manufacturer 3-year",
  area_id: "a1",
}
const itemC2 = {
  id: "c2",
  name: "Toaster",
  type: "appliances",
  converted_original_price: 50,
  current_price: 40,
  area_id: "a1",
}

const areas = [{ id: "a1", name: "Kitchen Counter", location_id: "loc1" }]
const locations = [{ id: "loc1", name: "Kitchen" }]

function baseHooks() {
  mockUseCurrentGroup.mockReturnValue({
    currentGroup: baseGroup,
  } as unknown as ReturnType<typeof useCurrentGroup>)
  mockUseAreas.mockReturnValue({
    data: areas,
    isLoading: false,
    isError: false,
  } as unknown as ReturnType<typeof useAreas>)
  mockUseLocations.mockReturnValue({
    data: locations,
    isLoading: false,
    isError: false,
  } as unknown as ReturnType<typeof useLocations>)
  mockUseFiles.mockReturnValue({
    data: { files: [], total: 0 },
    isSuccess: true,
    isLoading: false,
    isError: false,
  } as unknown as ReturnType<typeof useFiles>)
  mockSellers({ data: [{ id: "s1", name: "Hardware Store", item_count: 1 }] })
}

function mockSellers(state: { data?: unknown[]; isLoading?: boolean; isError?: boolean }) {
  mockUseSellers.mockReturnValue({
    data: state.data,
    isLoading: state.isLoading ?? false,
    isError: state.isError ?? false,
  } as unknown as ReturnType<typeof useSellers>)
}

afterEach(() => {
  vi.clearAllMocks()
})

describe("<InsuranceReportPage /> — item mode", () => {
  beforeEach(() => {
    baseHooks()
    mockUseAllCommodities.mockReturnValue({
      data: { commodities: [itemC1, itemC2], total: 2, covers: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useAllCommodities>)
    mockUseCommodity.mockReturnValue({
      data: { commodity: itemC1, meta: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useCommodity>)
  })

  it("waits for the print variants before asking the browser to print", async () => {
    const user = userEvent.setup()
    const print = vi.spyOn(window, "print").mockImplementation(() => {})
    let resolve = () => {}
    const promise = new Promise<void>((ready) => {
      resolve = ready
    })
    mockUseFiles.mockReturnValue({
      data: {
        files: [
          {
            file: { id: "f", title: "Machine" },
            signedUrl: { url: "/original", thumbnails: { medium: "/medium", large: "/large" } },
          },
        ],
        total: 1,
      },
      isSuccess: true,
    } as unknown as ReturnType<typeof useFiles>)
    try {
      renderPage("?mode=item&item=c1")
      const image = screen.getByAltText("Machine") as HTMLImageElement
      image.decode = vi.fn(() => promise)
      const printButton = screen.getByTestId("insurance-report-print")
      await user.click(printButton)
      expect(image.closest("picture")?.querySelector("source[media=all]")).toHaveAttribute(
        "srcset",
        "/large"
      )
      expect(image.decode).toHaveBeenCalled()
      expect(printButton).toBeDisabled()
      expect(print).not.toHaveBeenCalled()
      resolve()
      await waitFor(() => expect(print).toHaveBeenCalledOnce())
      expect(printButton).toBeEnabled()
    } finally {
      print.mockRestore()
    }
  })

  it("renders the selected item's report with its fields", () => {
    renderPage("?mode=item&item=c1")
    const report = screen.getByTestId("report-item")
    expect(within(report).getByText("Espresso Machine")).toBeInTheDocument()
    expect(within(report).getByText("Item Insurance Report")).toBeInTheDocument()
    // Type → commodities:type.* catalogue, serial, area breadcrumb.
    expect(within(report).getByText("SN-12345")).toBeInTheDocument()
    expect(within(report).getByText("Kitchen · Kitchen Counter")).toBeInTheDocument()
    // Currency uses the group / purchase currency.
    expect(within(report).getByText("$700.00")).toBeInTheDocument()
    expect(within(report).getByText("$650.00")).toBeInTheDocument()
    // Warranty notes surface.
    expect(within(report).getByText("Manufacturer 3-year")).toBeInTheDocument()
  })

  it("titles the item with its brand and puts the model under it (#2804)", () => {
    mockUseCommodity.mockReturnValue({
      data: { commodity: { ...itemC1, brand: "Gaggia", model: "Classic Pro" }, meta: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useCommodity>)
    renderPage("?mode=item&item=c1")
    const report = screen.getByTestId("report-item")
    expect(within(report).getByRole("heading", { level: 1 })).toHaveTextContent(
      "Gaggia Espresso Machine"
    )
    expect(within(report).getByText("Classic Pro")).toBeInTheDocument()
    // The model replaces the short name as the subtitle.
    expect(within(report).queryByText("Gaggia", { exact: true })).toBeNull()
  })

  it("prints the item's seller by name (#2804)", () => {
    mockUseCommodity.mockReturnValue({
      data: { commodity: { ...itemC1, seller_id: "s1" }, meta: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useCommodity>)
    renderPage("?mode=item&item=c1")
    expect(
      within(screen.getByTestId("report-item")).getByText("Hardware Store")
    ).toBeInTheDocument()
  })

  it("waits for the sellers instead of printing the seller as missing", () => {
    mockUseCommodity.mockReturnValue({
      data: { commodity: { ...itemC1, seller_id: "s1" }, meta: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useCommodity>)
    mockSellers({ isLoading: true })
    renderPage("?mode=item&item=c1")
    expect(screen.getByTestId("insurance-report-loading")).toBeInTheDocument()
    expect(screen.queryByTestId("report-item")).toBeNull()
  })

  it("does not wait for the sellers when the item has none", () => {
    mockSellers({ isLoading: true })
    renderPage("?mode=item&item=c1")
    expect(screen.queryByTestId("insurance-report-loading")).toBeNull()
    expect(screen.getByTestId("report-item")).toBeInTheDocument()
  })

  it("leaves the seller empty with a note when the sellers cannot be loaded", () => {
    mockUseCommodity.mockReturnValue({
      data: { commodity: { ...itemC1, seller_id: "s1" }, meta: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useCommodity>)
    mockSellers({ isError: true })
    renderPage("?mode=item&item=c1")
    expect(screen.queryByTestId("insurance-report-error")).toBeNull()
    const report = screen.getByTestId("report-item")
    expect(within(report).getByTestId("report-value-unavailable")).toHaveTextContent(
      "Could not load the seller."
    )
    // The rest of the report is there.
    expect(within(report).getByText("SN-12345")).toBeInTheDocument()
  })

  it("detail fetch honors the raw item param even when it is absent from the list", () => {
    // The active-only selector list (useAllCommodities) holds c1/c2, but the
    // URL deep-links a sold item `c9` that the list omits. The DETAIL fetch
    // must honor the RAW param — NOT silently fall back to the first list
    // entry (#1370 review #2). We assert the page passed `c9` (not `c1`) to
    // useCommodity, which is the load-bearing contract; gating the detail
    // fetch on list membership is exactly the bug being fixed.
    const soldItem = {
      id: "c9",
      name: "Retired Projector",
      type: "electronics",
      converted_original_price: 300,
      current_price: 120,
      area_id: "a1",
    }
    mockUseCommodity.mockReturnValue({
      data: { commodity: soldItem, meta: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useCommodity>)
    renderPage("?mode=item&item=c9")
    // The page must have asked for c9 (the raw param), never c1 (first list
    // item). useCommodity is called as `useCommodity(id, { enabled })`.
    const requestedIds = mockUseCommodity.mock.calls.map((call) => call[0])
    expect(requestedIds).toContain("c9")
    expect(requestedIds).not.toContain("c1")
    // And the rendered subject is c9, not the first list entry.
    const report = screen.getByTestId("report-item")
    expect(within(report).getByText("Retired Projector")).toBeInTheDocument()
    expect(screen.getByTestId("insurance-report-item-select")).toHaveTextContent(
      "Retired Projector"
    )
    expect(screen.getByTestId("insurance-report-print")).toBeEnabled()
    expect(mockUseFiles).toHaveBeenCalledWith(
      expect.objectContaining({ linkedEntityId: "c9", category: "images", type: "image" }),
      {
        enabled: true,
      }
    )
  })

  it("shows a linked draft even when there are no regular items", () => {
    mockUseAllCommodities.mockReturnValue({
      data: { commodities: [], total: 0, covers: {} },
    } as unknown as ReturnType<typeof useAllCommodities>)
    mockUseCommodity.mockReturnValue({
      data: { commodity: { ...itemC1, draft: true } },
    } as unknown as ReturnType<typeof useCommodity>)
    renderPage("?mode=item&item=c1")
    expect(screen.getByTestId("insurance-report-item-select")).toHaveTextContent("Espresso Machine")
    expect(screen.getByTestId("insurance-report-print")).toBeEnabled()
  })

  it.each(["loading", "error"])(
    "never substitutes a regular item during a deep link %s",
    (state) => {
      mockUseCommodity.mockReturnValue({
        isLoading: state === "loading",
        isError: state === "error",
      } as unknown as ReturnType<typeof useCommodity>)
      renderPage("?mode=item&item=absent")
      expect(screen.getByTestId("insurance-report-item-select")).not.toHaveTextContent(
        "Espresso Machine"
      )
      expect(screen.getByTestId(`insurance-report-${state}`)).toBeInTheDocument()
      expect(screen.queryByTestId("report-item")).not.toBeInTheDocument()
      expect(screen.getByTestId("insurance-report-print")).toBeDisabled()
    }
  )

  it("keeps a paused first photo request out of the printable sheet", () => {
    mockUseFiles.mockReturnValue({
      fetchStatus: "paused",
      isLoading: false,
      isSuccess: false,
    } as unknown as ReturnType<typeof useFiles>)
    renderPage("?mode=item&item=c1")
    expect(screen.getByTestId("insurance-report-print")).toBeDisabled()
    expect(screen.queryByTestId("report-item")).not.toBeInTheDocument()
  })

  it("offers a retry instead of printing without photos after a failed request", async () => {
    const user = userEvent.setup()
    const refetch = vi.fn()
    mockUseFiles.mockReturnValue({
      isError: true,
      refetch,
    } as unknown as ReturnType<typeof useFiles>)
    renderPage("?mode=item&item=c1")
    expect(screen.getByTestId("insurance-report-print")).toBeDisabled()
    expect(screen.queryByTestId("report-item")).not.toBeInTheDocument()
    await user.click(screen.getByRole("button", { name: "Try again" }))
    expect(refetch).toHaveBeenCalledOnce()
  })

  it("withholds the previous item's pictures and printing while the new photos load", () => {
    mockUseFiles.mockReturnValue({
      isSuccess: true,
      isPlaceholderData: true,
      data: {
        files: [
          {
            file: { id: "previous", title: "Previous photo" },
            signedUrl: { url: "/previous.jpg" },
          },
        ],
        total: 1,
      },
    } as unknown as ReturnType<typeof useFiles>)
    renderPage("?mode=item&item=c1")
    expect(screen.getByTestId("insurance-report-print")).toBeDisabled()
    expect(screen.queryByAltText("Previous photo")).not.toBeInTheDocument()
  })
})

describe("<InsuranceReportPage /> — location mode", () => {
  beforeEach(() => {
    baseHooks()
    mockUseAllCommodities.mockReturnValue({
      data: { commodities: [itemC1, itemC2], total: 2, covers: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useAllCommodities>)
    mockUseCommodity.mockReturnValue({
      data: undefined,
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useCommodity>)
  })

  it("renders each item and the correct location totals", () => {
    renderPage("?mode=location&location=loc1")
    const report = screen.getByTestId("report-location")
    expect(within(report).getByText("Location Insurance Report")).toBeInTheDocument()
    // Both items in the location render as per-item sections.
    expect(within(report).getAllByTestId("report-location-item")).toHaveLength(2)
    expect(within(report).getByText("Espresso Machine")).toBeInTheDocument()
    expect(within(report).getByText("Toaster")).toBeInTheDocument()
    // Totals: count 2, purchase 700+50=750, value 650+40=690.
    expect(within(report).getByText("$750.00")).toBeInTheDocument()
    expect(within(report).getByText("$690.00")).toBeInTheDocument()
  })

  it("waits for the sellers only when an item of the location has one", () => {
    mockSellers({ isLoading: true })
    const { unmount } = renderPage("?mode=location&location=loc1")
    expect(screen.queryByTestId("insurance-report-loading")).toBeNull()
    expect(screen.getByTestId("report-location")).toBeInTheDocument()
    unmount()

    mockUseAllCommodities.mockReturnValue({
      data: { commodities: [{ ...itemC1, seller_id: "s1" }, itemC2], total: 2, covers: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useAllCommodities>)
    renderPage("?mode=location&location=loc1")
    expect(screen.getByTestId("insurance-report-loading")).toBeInTheDocument()
    expect(screen.queryByTestId("report-location")).toBeNull()
  })

  it("leaves the seller empty with a note in location mode when the sellers fail", () => {
    mockUseAllCommodities.mockReturnValue({
      data: { commodities: [{ ...itemC1, seller_id: "s9" }, itemC2], total: 2, covers: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useAllCommodities>)
    mockSellers({ isError: true })
    renderPage("?mode=location&location=loc1")
    expect(screen.queryByTestId("insurance-report-error")).toBeNull()
    const report = screen.getByTestId("report-location")
    // Only the item with a seller gets the note; the other one has none.
    expect(within(report).getAllByTestId("report-value-unavailable")).toHaveLength(1)
    expect(within(report).getAllByTestId("report-location-item")).toHaveLength(2)
  })

  it("leaves unknown prices out of the totals and says so, but shows a zero", () => {
    const gift = { id: "c3", name: "Grandfather clock", type: "furniture", area_id: "a1" }
    const free = {
      id: "c4",
      name: "Free chair",
      type: "furniture",
      original_price: "0",
      original_price_currency: "USD",
      current_price: "0",
      area_id: "a1",
    }
    mockUseAllCommodities.mockReturnValue({
      data: { commodities: [itemC1, gift, free], total: 3, covers: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useAllCommodities>)
    renderPage("?mode=location&location=loc1")
    const report = screen.getByTestId("report-location")
    const purchase = within(report).getByTestId("report-location-total-purchase")
    expect(purchase).toHaveTextContent("$700.00")
    expect(purchase).toHaveTextContent("Excludes 1 item without a purchase price")
    const value = within(report).getByTestId("report-location-total-value")
    expect(value).toHaveTextContent("$650.00")
    expect(value).toHaveTextContent("Excludes 1 item without a value")

    const [, giftSection, freeSection] = within(report).getAllByTestId("report-location-item")
    expect(giftSection).not.toHaveTextContent("$0.00")
    expect(freeSection).toHaveTextContent("$0.00")
  })

  it("values an item without a current value at its purchase price, as the dashboard does", () => {
    const bookshelf = {
      id: "c5",
      name: "Bookshelf",
      type: "furniture",
      original_price: "120",
      original_price_currency: "USD",
      area_id: "a1",
    }
    mockUseAllCommodities.mockReturnValue({
      data: { commodities: [itemC1, bookshelf], total: 2, covers: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useAllCommodities>)
    renderPage("?mode=location&location=loc1")
    const report = screen.getByTestId("report-location")
    const value = within(report).getByTestId("report-location-total-value")
    expect(value).toHaveTextContent("$770.00")
    expect(value).not.toHaveTextContent(/Excludes/)
    const [, bookshelfSection] = within(report).getAllByTestId("report-location-item")
    expect(within(bookshelfSection).getAllByText("$120.00")).toHaveLength(2)
  })

  it("shows the empty state when the location has no items", () => {
    mockUseAllCommodities.mockReturnValue({
      data: { commodities: [], total: 0, covers: {} },
      isLoading: false,
      isError: false,
    } as unknown as ReturnType<typeof useAllCommodities>)
    renderPage("?mode=location&location=loc1")
    expect(screen.getByTestId("report-location-empty")).toBeInTheDocument()
    expect(screen.getByText("No items found for this location.")).toBeInTheDocument()
  })
})
