import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { act, cleanup, render, screen } from "@testing-library/react"

import { ANNOUNCE_SETTLE_MS, LiveAnnouncer } from "@/components/ui/live-announcer"
import { announceToasts } from "@/components/ui/toast-announcer"

// The suite mocks sonner (test/setup.ts); these tests need its real toasts.
const { Toaster, toast } = await vi.importActual<typeof import("sonner")>("sonner")

function Page() {
  return (
    <>
      <button type="button">Add location</button>
      <LiveAnnouncer />
      <Toaster ref={announceToasts} />
    </>
  )
}

const said = () =>
  Array.from(screen.getByTestId("live-announcer").querySelectorAll("p"), (p) => p.textContent)

// Sonner shows a toast from a timeout, and the region waits for the focus
// to settle.
const settle = () =>
  act(async () => {
    await vi.advanceTimersByTimeAsync(ANNOUNCE_SETTLE_MS + 50)
  })

beforeEach(() => {
  vi.useFakeTimers()
})

afterEach(async () => {
  act(() => {
    toast.dismiss()
  })
  await act(async () => {
    await vi.runOnlyPendingTimersAsync()
  })
  cleanup()
  vi.useRealTimers()
})

describe("announceToasts", () => {
  it("turns Sonner's own live region off, so a toast is said once", async () => {
    render(<Page />)
    const list = screen.getByRole("region", { name: /notifications/i })
    expect(list).toHaveAttribute("aria-live", "off")

    screen.getByRole("button", { name: "Add location" }).focus()
    act(() => {
      toast.success("Location created.")
    })
    await act(async () => {
      await vi.advanceTimersByTimeAsync(50)
    })
    expect(screen.getByText("Location created.").closest("[data-sonner-toast]")).not.toBeNull()
    expect(said()).toEqual([])
    await settle()
    expect(said()).toEqual(["Location created."])
  })

  it("says the description and the action with the title", async () => {
    render(<Page />)
    screen.getByRole("button", { name: "Add location" }).focus()
    act(() => {
      toast.success("Item reviewed.", {
        description: "It is in the list again.",
        action: { label: "Undo", onClick: () => undefined },
      })
    })
    await settle()
    expect(said()).toEqual(["Item reviewed. It is in the list again. Undo"])
  })

  it("says a toast again when its text changes", async () => {
    render(<Page />)
    screen.getByRole("button", { name: "Add location" }).focus()
    let id: string | number = ""
    act(() => {
      id = toast.loading("Uploading…")
    })
    await settle()
    act(() => {
      toast.success("Uploaded.", { id })
    })
    await settle()
    expect(said()).toEqual(["Uploading…", "Uploaded."])
  })
})
