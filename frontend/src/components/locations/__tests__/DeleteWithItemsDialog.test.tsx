import { describe, expect, it, vi } from "vitest"
import { screen } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { DeleteWithItemsDialog } from "@/components/locations/DeleteWithItemsDialog"
import { renderWithProviders } from "@/test/render"

describe("<DeleteWithItemsDialog />", () => {
  it("defaults to unlink and resolves with the chosen strategy when confirmed", async () => {
    const user = userEvent.setup()
    const onResolve = vi.fn()
    renderWithProviders({
      children: (
        <DeleteWithItemsDialog
          open
          kind="area"
          name="Workshop"
          itemCount={3}
          onResolve={onResolve}
        />
      ),
    })

    // Confirm without changing the radio → the safe default (unlink).
    await user.click(screen.getByTestId("delete-with-items-confirm"))
    expect(onResolve).toHaveBeenCalledTimes(1)
    expect(onResolve).toHaveBeenCalledWith("unlink")
  })

  it("resolves with cascade once the destructive option is picked", async () => {
    const user = userEvent.setup()
    const onResolve = vi.fn()
    renderWithProviders({
      children: (
        <DeleteWithItemsDialog
          open
          kind="location"
          name="Garage"
          itemCount={5}
          areaCount={2}
          onResolve={onResolve}
        />
      ),
    })

    await user.click(screen.getByTestId("delete-with-items-cascade"))
    await user.click(screen.getByTestId("delete-with-items-confirm"))
    expect(onResolve).toHaveBeenCalledWith("cascade")
  })

  it("resolves with null when cancelled", async () => {
    const user = userEvent.setup()
    const onResolve = vi.fn()
    renderWithProviders({
      children: (
        <DeleteWithItemsDialog
          open
          kind="area"
          name="Workshop"
          itemCount={1}
          onResolve={onResolve}
        />
      ),
    })

    await user.click(screen.getByTestId("delete-with-items-cancel"))
    expect(onResolve).toHaveBeenCalledTimes(1)
    expect(onResolve).toHaveBeenCalledWith(null)
  })

  it("renders the location unlink copy (areas removed, items survive)", () => {
    renderWithProviders({
      children: (
        <DeleteWithItemsDialog
          open
          kind="location"
          name="Garage"
          itemCount={4}
          areaCount={2}
          onResolve={vi.fn()}
        />
      ),
    })

    // The unlink option must make the "areas removed / items survive"
    // contract explicit (#2137 copy requirement).
    expect(screen.getByText(/areas are removed \(the items survive\)/i)).toBeInTheDocument()
  })

  // The item counts on the location pages leave inactive items out, and the
  // delete acts on them too; the description says how many of the items
  // are inactive, so the two numbers do not seem to disagree (#3356).
  it.each([
    {
      kind: "location" as const,
      itemCount: 23,
      inactiveCount: 5,
      text: "This location still holds 23 items, 5 of them inactive. Choose what happens to them.",
    },
    {
      kind: "area" as const,
      itemCount: 1,
      inactiveCount: 1,
      text: "This area still holds 1 inactive item. Choose what happens to it.",
    },
    {
      kind: "location" as const,
      itemCount: 4,
      inactiveCount: 0,
      text: "This location still holds 4 items. Choose what happens to them.",
    },
  ])(
    "says that $inactiveCount of the $itemCount items of the $kind are inactive",
    ({ kind, itemCount, inactiveCount, text }) => {
      renderWithProviders({
        children: (
          <DeleteWithItemsDialog
            open
            kind={kind}
            name="Home"
            itemCount={itemCount}
            inactiveCount={inactiveCount}
            areaCount={2}
            onResolve={vi.fn()}
          />
        ),
      })

      expect(screen.getByText(text)).toBeInTheDocument()
    }
  )
})
