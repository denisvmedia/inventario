import type { ReactNode } from "react"
import { render, screen } from "@testing-library/react"
import { MemoryRouter } from "react-router-dom"
import { beforeEach, describe, expect, it, vi } from "vitest"

import { ReportsAnalyticsPage } from "@/pages/reports/ReportsAnalyticsPage"
import { useCurrentGroup } from "@/features/group/GroupContext"

// The overview reads a dozen queries; a marker stands in for it, so the
// test sees only whether the page mounts it.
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

describe("ReportsAnalyticsPage", () => {
  it("renders the overview under its own heading with a way back", async () => {
    renderAt(<ReportsAnalyticsPage />)

    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Analytics")
    const back = screen.getByRole("link", { name: "Back to reports" })
    expect(back).toHaveAttribute("href", "/g/my%20home/reports")
    expect(await screen.findByTestId("page-dashboard")).toBeInTheDocument()
  })
})
