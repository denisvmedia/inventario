import { afterEach, describe, expect, it, vi } from "vitest"
import { act, cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react"

import { useToasterFocus } from "@/components/ui/toaster-focus"
import { toastSpies } from "@/test/global-mocks"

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

async function showToast(
  message: string,
  options: Parameters<typeof toast>[1] = { duration: Infinity }
): Promise<HTMLElement> {
  act(() => {
    toast(message, options)
  })
  const text = await screen.findByText(message)
  return text.closest<HTMLElement>("[data-sonner-toast]")!
}

const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms))

afterEach(() => {
  act(() => {
    toast.dismiss()
  })
  cleanup()
  toastSpies.getToasts.mockImplementation(() => [])
  toastSpies.dismiss.mockImplementation(() => undefined)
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

  it("keeps a focused toast past its duration and times it out once the focus leaves", async () => {
    render(<Page />)
    const before = screen.getByRole("button", { name: "Add reminder" })
    const item = await showToast("Item saved.", { duration: 300 })
    act(() => item.focus())
    await wait(700)
    expect(screen.getByText("Item saved.")).toBeInTheDocument()
    act(() => before.focus())
    await waitFor(() => expect(screen.queryByText("Item saved.")).not.toBeInTheDocument())
  })

  it("keeps a toast while its action has the focus", async () => {
    render(<Page />)
    const before = screen.getByRole("button", { name: "Add reminder" })
    await showToast("Item deleted.", {
      duration: 300,
      action: { label: "Undo", onClick: () => {} },
    })
    const undo = screen.getByRole("button", { name: "Undo" })
    act(() => undo.focus())
    await wait(700)
    expect(screen.getByText("Item deleted.")).toBeInTheDocument()
    act(() => before.focus())
    await waitFor(() => expect(screen.queryByText("Item deleted.")).not.toBeInTheDocument())
  })

  it("times out the other toasts once a focused toast is dismissed", async () => {
    render(<Page />)
    const item = await showToast("Item saved.", { duration: 300 })
    await showToast("Photo added.", { duration: 300 })
    act(() => item.focus())
    await wait(500)
    expect(screen.getByText("Photo added.")).toBeInTheDocument()
    act(() => {
      toast.dismiss()
    })
    await waitFor(() => expect(screen.queryByText("Item saved.")).not.toBeInTheDocument())
    // A later toast is not held by a pause the dismissed one left behind.
    await showToast("Tag added.", { duration: 300 })
    await waitFor(() => expect(screen.queryByText("Tag added.")).not.toBeInTheDocument())
  })

  it("dismisses the focused toast on Escape and gives the focus back", async () => {
    toastSpies.getToasts.mockImplementation(() => toast.getToasts())
    toastSpies.dismiss.mockImplementation((id?: string | number) => toast.dismiss(id))
    render(<Page />)
    const before = screen.getByRole("button", { name: "Add reminder" })
    await showToast("Photo added.")
    const item = await showToast("Item saved.")
    before.focus()
    item.focus()
    fireEvent.keyDown(item, { key: "Escape", code: "Escape" })
    await waitFor(() => expect(screen.queryByText("Item saved.")).not.toBeInTheDocument())
    expect(screen.getByText("Photo added.")).toBeInTheDocument()
    await waitFor(() => expect(before).toHaveFocus())
  })
})
