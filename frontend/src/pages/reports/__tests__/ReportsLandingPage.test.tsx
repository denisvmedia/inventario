import type { ReactNode } from "react"
import { render, screen, within } from "@testing-library/react"
import { MemoryRouter } from "react-router-dom"
import { beforeEach, describe, expect, it, vi } from "vitest"

import { ReportsLandingPage } from "@/pages/reports/ReportsLandingPage"
import { useCurrentGroup } from "@/features/group/GroupContext"

// The overview reads a dozen queries; a marker stands in for it, so the
// tests see only whether a page mounts it.
vi.mock("@/components/dashboard/InventoryOverview", () => ({
  InventoryOverview: () => <section data-testid="page-dashboard" />,
}))
vi.mock("@/features/group/GroupContext", async () => {
  const actual = await vi.importActual<object>("@/features/group/GroupContext")
  return { ...actual, useCurrentGroup: vi.fn() }
})

const mockUseCurrentGroup = vi.mocked(useCurrentGroup)

function renderAt(page: ReactNode) {
  return render(<MemoryRouter>{page}</MemoryRouter>)
}

beforeEach(() => {
  mockUseCurrentGroup.mockReturnValue({
    currentGroup: { id: "g1", slug: "my home", name: "My home" },
  } as unknown as ReturnType<typeof useCurrentGroup>)
})

describe("ReportsLandingPage", () => {
  it("offers Analytics and then Insurance Report as links", () => {
    renderAt(<ReportsLandingPage />)

    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Reports & Analytics")
    const links = within(screen.getByTestId("reports-tiles")).getAllByRole("link")
    expect(links.map((a) => a.getAttribute("href"))).toEqual([
      "/g/my%20home/reports/analytics",
      "/g/my%20home/reports/insurance",
    ])
    expect(links[0]).toHaveAccessibleName("Analytics")
    expect(links[0]).toHaveAccessibleDescription(
      "Group totals, items by type, recently added items and saved views."
    )
    expect(links[1]).toHaveAccessibleName("Insurance Report")
  })

  it("does not mount the overview", async () => {
    renderAt(<ReportsLandingPage />)
    // Give a lazy import the chance to resolve before checking it is absent.
    await new Promise((resolve) => setTimeout(resolve, 0))
    expect(screen.queryByTestId("page-dashboard")).toBeNull()
  })

  it("renders the tiles without links until the group is known", () => {
    mockUseCurrentGroup.mockReturnValue({ currentGroup: null } as unknown as ReturnType<
      typeof useCurrentGroup
    >)
    renderAt(<ReportsLandingPage />)
    expect(screen.getByTestId("reports-card-analytics")).toBeInTheDocument()
    expect(screen.queryAllByRole("link")).toEqual([])
  })
})
