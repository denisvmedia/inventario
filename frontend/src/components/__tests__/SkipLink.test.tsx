import { describe, expect, it } from "vitest"
import { render, screen } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"

import { SkipLink } from "@/components/SkipLink"
import { MAIN_CONTENT_ID } from "@/components/ui/focus-recovery"

function Shell() {
  return (
    <>
      <SkipLink />
      <nav aria-label="Sidebar">
        <a href="/items">All Items</a>
        <a href="/locations">Locations</a>
      </nav>
      <main id={MAIN_CONTENT_ID}>
        <a href="/locations">Back to locations</a>
        <h1>Kitchen</h1>
        <button type="button">Edit</button>
      </main>
    </>
  )
}

describe("SkipLink", () => {
  it("is the first Tab stop and moves the focus to the start of the page", async () => {
    const user = userEvent.setup()
    render(<Shell />)
    await user.tab()
    const skip = screen.getByRole("link", { name: "Skip to main content" })
    expect(skip).toHaveFocus()
    await user.keyboard("{Enter}")
    const main = screen.getByRole("main")
    expect(main).toHaveFocus()
    // The URL keeps no hash, and the next Tab goes to the page's first
    // control, the back link before the heading.
    expect(window.location.hash).toBe("")
    await user.tab()
    expect(screen.getByRole("link", { name: "Back to locations" })).toHaveFocus()
    expect(main).not.toHaveAttribute("tabindex")
  })

  it("stays above the screen until it has the focus", () => {
    render(<Shell />)
    const skip = screen.getByRole("link", { name: "Skip to main content" })
    expect(skip).toHaveClass("fixed", "top-0", "-translate-y-full", "focus:translate-y-2")
    expect(skip).toHaveAttribute("href", `#${MAIN_CONTENT_ID}`)
  })

  it("has no axe violations", async () => {
    const { container } = render(<Shell />)
    expect(await axe(container)).toHaveNoViolations()
  })
})
