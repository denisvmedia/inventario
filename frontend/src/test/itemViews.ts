import { screen, waitFor, within } from "@testing-library/react"
import type { UserEvent } from "@testing-library/user-event"
import { expect } from "vitest"

// A cover as the API sends it on an item reference (jsonapi.CommodityCover).
export function coverPayload(id: string) {
  return {
    file_id: `file-${id}`,
    thumbnails: {
      small: `https://files.test/${id}-small.jpg`,
      medium: `https://files.test/${id}-medium.jpg`,
    },
    source: "first_photo" as const,
  }
}

interface EveryViewOptions {
  // The page's collection prefix: the toggle is `${prefix}-view-*`, the
  // collection `${prefix}-list`, the table `${prefix}-table`.
  prefix: string
  rowTestId: string
  // The item's id in coverPayload, or undefined for a row without a photo.
  coverId?: string
  // Texts the row shows in every layout.
  texts: string[]
  storageKey: string
}

// Walks a Follow-up page through its three layouts, starting from the
// default photo cards, and checks that the row shows its photo and facts
// in each and that the page keeps the last choice under its storage key.
export async function expectRowInEveryView(user: UserEvent, opts: EveryViewOptions) {
  const { prefix, rowTestId, coverId, texts, storageKey } = opts
  const list = await screen.findByTestId(`${prefix}-list`)
  expect(list).toHaveAttribute("data-view", "grid")
  const toggle = screen.getByRole("group", { name: "Layout" })
  expect(within(toggle).getByRole("button", { name: "Photo cards" })).toHaveAttribute(
    "aria-pressed",
    "true"
  )
  for (const view of ["grid", "compact", "list"] as const) {
    if (view !== "grid") {
      await user.click(screen.getByTestId(`${prefix}-view-${view}`))
      await waitFor(() =>
        expect(screen.getByTestId(`${prefix}-list`)).toHaveAttribute("data-view", view)
      )
      expect(screen.getByTestId(`${prefix}-view-${view}`)).toHaveAttribute("aria-pressed", "true")
      expect(localStorage.getItem(storageKey)).toBe(view)
    }
    const row = screen.getByTestId(rowTestId)
    if (view === "list") {
      expect(within(screen.getByTestId(`${prefix}-table`)).getByTestId(rowTestId)).toBe(row)
    } else {
      expect(row).toHaveAttribute("data-view", view)
    }
    const thumb = within(row).getByTestId(`${prefix}-thumb`)
    if (coverId) {
      expect(thumb).toHaveAttribute("data-state", "image")
      expect(thumb.querySelector("img")?.getAttribute("src")).toContain(
        `https://files.test/${coverId}-`
      )
    } else {
      expect(thumb).toHaveAttribute("data-state", "fallback")
    }
    for (const text of texts) expect(row).toHaveTextContent(text)
  }
}
