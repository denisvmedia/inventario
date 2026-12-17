import { afterEach, beforeEach, describe, expect, it } from "vitest"
import { render, screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { Link, MemoryRouter, Route, Routes } from "react-router-dom"

import { installFocusRecovery, MAIN_CONTENT_ID } from "@/components/ui/focus-recovery"
import { usePageChangeFocus } from "@/hooks/usePageChangeFocus"

const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms))

// A shell with a sidebar of links outside the main region, as Shell lays
// out its sidebar and page.
function Layout() {
  usePageChangeFocus()
  return (
    <>
      <nav aria-label="Sidebar">
        <Link to="/items">Items</Link>
        <Link to="/locations">Locations</Link>
        <Link to="/locations?sort=name">Sort by name</Link>
        <Link to="/locations#area-2">Second area</Link>
      </nav>
      <main id={MAIN_CONTENT_ID}>
        <Routes>
          <Route path="/items" element={<h1>Items</h1>} />
          <Route path="/locations" element={<h1>Locations</h1>} />
        </Routes>
      </main>
    </>
  )
}

function renderShell() {
  return render(
    <MemoryRouter initialEntries={["/items"]}>
      <Layout />
    </MemoryRouter>
  )
}

describe("usePageChangeFocus", () => {
  let stop: () => void

  beforeEach(() => {
    stop = installFocusRecovery()
  })

  afterEach(() => {
    stop()
  })

  it("moves the focus from the sidebar link to the heading of the page it opened", async () => {
    const user = userEvent.setup()
    renderShell()
    const link = screen.getByRole("link", { name: "Locations" })
    link.focus()
    await user.keyboard("{Enter}")
    const heading = await screen.findByRole("heading", { name: "Locations" })
    await waitFor(() => expect(heading).toHaveFocus())
  })

  it("leaves the focus alone on the first page", async () => {
    renderShell()
    await wait(120)
    expect(document.activeElement).toBe(document.body)
  })

  it("leaves the focus on a link that changes only the query string or the hash", async () => {
    const user = userEvent.setup()
    renderShell()
    await user.click(screen.getByRole("link", { name: "Locations" }))
    await screen.findByRole("heading", { name: "Locations" })
    for (const name of ["Sort by name", "Second area"]) {
      const link = screen.getByRole("link", { name })
      link.focus()
      await user.keyboard("{Enter}")
      await wait(120)
      expect(link).toHaveFocus()
    }
  })
})
