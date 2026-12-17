import { afterEach, describe, expect, it, vi } from "vitest"
import { act, cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react"

import { useToasterFocus } from "@/components/ui/toaster-focus"

// The suite mocks sonner (test/setup.ts); these tests need its real focus
// handling.
const { Toaster, toast } = await vi.importActual<typeof import("sonner")>("sonner")

function Page() {
  useToasterFocus()
  return (
    <>
      <button type="button">Add reminder</button>
      <Toaster />
    </>
  )
}

async function showToast(message: string): Promise<HTMLElement> {
  act(() => {
    toast(message, { duration: Infinity })
  })
  const text = await screen.findByText(message)
  return text.closest<HTMLElement>("[data-sonner-toast]")!
}

afterEach(() => {
  act(() => {
    toast.dismiss()
  })
  cleanup()
})

describe("useToasterFocus", () => {
  it("lets the focus leave a toast reached with Tab instead of sending it back", async () => {
    render(<Page />)
    const before = screen.getByRole("button", { name: "Add reminder" })
    const item = await showToast("Item saved.")
    before.focus()
    item.focus()
    expect(item).toHaveFocus()
    // Tab past the last toast leaves the page.
    act(() => item.blur())
    await new Promise((resolve) => setTimeout(resolve, 10))
    expect(before).not.toHaveFocus()
    expect(document.activeElement).toBe(document.body)
  })

  it("gives the focus back to the control before a focused toast that goes away", async () => {
    render(<Page />)
    const before = screen.getByRole("button", { name: "Add reminder" })
    const item = await showToast("Item saved.")
    before.focus()
    item.focus()
    act(() => {
      toast.dismiss()
    })
    await waitFor(() => expect(screen.queryByText("Item saved.")).not.toBeInTheDocument())
    await waitFor(() => expect(before).toHaveFocus())
  })

  it("keeps Sonner's return for a visit through the hotkey", async () => {
    render(<Page />)
    const before = screen.getByRole("button", { name: "Add reminder" })
    const item = await showToast("Item saved.")
    before.focus()
    fireEvent.keyDown(document, { key: "t", code: "KeyT", altKey: true })
    const list = item.closest<HTMLElement>("[data-sonner-toaster]")!
    await waitFor(() => expect(list).toHaveFocus())
    item.focus()
    act(() => item.blur())
    await waitFor(() => expect(before).toHaveFocus())
  })
})
