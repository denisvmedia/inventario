import { useState } from "react"
import { describe, expect, it, vi } from "vitest"
import { fireEvent, render, screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog"
import { pageHeading, useDialogReturnFocus } from "@/components/ui/dialog-focus"

// A controlled dialog opened by a plain button: Radix has no trigger to
// give the focus back to (#3302).
function Harness({
  showLauncher = true,
  fallback,
}: {
  showLauncher?: boolean
  fallback?: () => HTMLElement | null
}) {
  const [open, setOpen] = useState(false)
  const [launcherShown, setLauncherShown] = useState(showLauncher)
  const focus = useDialogReturnFocus({ fallback })
  return (
    <main>
      <h1>Items</h1>
      <Button type="button" data-testid="other">
        Other
      </Button>
      {launcherShown ? (
        <Button type="button" onClick={() => setOpen(true)}>
          Add item
        </Button>
      ) : null}
      <Dialog open={open} onOpenChange={setOpen}>
        <DialogContent {...focus}>
          <DialogTitle>Add item</DialogTitle>
          <DialogDescription>Item form</DialogDescription>
          <input aria-label="Name" />
          <Button
            type="button"
            onClick={() => {
              setLauncherShown(false)
              setOpen(false)
            }}
          >
            Close and remove the launcher
          </Button>
        </DialogContent>
      </Dialog>
    </main>
  )
}

// A dialog opened and closed by its owner, like a sheet that follows the
// route: Back closes it.
function Controlled({ open }: { open: boolean }) {
  const focus = useDialogReturnFocus({})
  return (
    <>
      <Button type="button">Open</Button>
      <Button type="button">Other</Button>
      <Dialog open={open}>
        <DialogContent {...focus}>
          <DialogTitle>Quick view</DialogTitle>
          <DialogDescription>An item</DialogDescription>
        </DialogContent>
      </Dialog>
    </>
  )
}

describe("useDialogReturnFocus", () => {
  it("gives the focus back to the button that opened the dialog", async () => {
    const user = userEvent.setup()
    render(<Harness />)
    const launcher = screen.getByRole("button", { name: "Add item" })
    launcher.focus()
    await user.keyboard("{Enter}")
    await screen.findByRole("dialog")
    await user.keyboard("{Escape}")
    await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument())
    await waitFor(() => expect(launcher).toHaveFocus())
  })

  it("focuses the fallback, without scrolling, when the launcher is gone", async () => {
    const user = userEvent.setup()
    const focus = vi.spyOn(HTMLElement.prototype, "focus")
    render(<Harness fallback={pageHeading} />)
    await user.click(screen.getByRole("button", { name: "Add item" }))
    await user.click(await screen.findByRole("button", { name: "Close and remove the launcher" }))
    const heading = screen.getByRole("heading", { name: "Items" })
    await waitFor(() => expect(heading).toHaveFocus())
    expect(heading).toHaveAttribute("tabindex", "-1")
    // A list scrolled down on a phone stays where it was.
    const onHeading = focus.mock.contexts.flatMap((el, i) =>
      el === heading ? [focus.mock.calls[i]] : []
    )
    expect(onHeading).toEqual([[{ preventScroll: true }]])
    focus.mockRestore()
  })

  it("gives the focus to the trigger when nothing had it at the opening", async () => {
    // Safari does not focus a button on click, so a trigger opened with the
    // pointer leaves the focus on <body>.
    const user = userEvent.setup()
    render(
      <Dialog>
        <DialogTrigger asChild>
          <Button type="button">Filters</Button>
        </DialogTrigger>
        <DialogContent>
          <DialogTitle>Filters</DialogTitle>
          <DialogDescription>Narrow the list</DialogDescription>
        </DialogContent>
      </Dialog>
    )
    const trigger = screen.getByRole("button", { name: "Filters" })
    fireEvent.click(trigger)
    expect(trigger).not.toHaveFocus()
    await screen.findByRole("dialog")
    await user.keyboard("{Escape}")
    await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument())
    await waitFor(() => expect(trigger).toHaveFocus())
  })

  it("leaves the focus on a control focused while the dialog closed", async () => {
    const { rerender } = render(<Controlled open={false} />)
    const launcher = screen.getByRole("button", { name: "Open" })
    launcher.focus()
    rerender(<Controlled open />)
    await screen.findByRole("dialog")
    rerender(<Controlled open={false} />)
    // Before the close handler runs, the person goes on to another control.
    screen.getByRole("button", { name: "Other" }).focus()
    await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument())
    // Radix runs the close handler in a timeout after the content is gone.
    await new Promise((resolve) => setTimeout(resolve, 10))
    expect(screen.getByRole("button", { name: "Other" })).toHaveFocus()
  })

  it("leaves the focus in another dialog that is open", async () => {
    const user = userEvent.setup()
    let blurs = 0
    function Two() {
      const [first, setFirst] = useState(false)
      const [second, setSecond] = useState(false)
      const focus = useDialogReturnFocus({})
      return (
        <>
          <Button type="button" onClick={() => setFirst(true)}>
            Open
          </Button>
          <Dialog open={first} onOpenChange={setFirst}>
            <DialogContent {...focus}>
              <DialogTitle>First</DialogTitle>
              <DialogDescription>First dialog</DialogDescription>
              <Button
                type="button"
                onClick={() => {
                  setFirst(false)
                  setSecond(true)
                }}
              >
                Next
              </Button>
            </DialogContent>
          </Dialog>
          <Dialog open={second} onOpenChange={setSecond}>
            <DialogContent>
              <DialogTitle>Second</DialogTitle>
              <DialogDescription>Second dialog</DialogDescription>
              <input aria-label="Second field" onBlur={() => blurs++} />
            </DialogContent>
          </Dialog>
        </>
      )
    }
    render(<Two />)
    await user.click(screen.getByRole("button", { name: "Open" }))
    await user.click(await screen.findByRole("button", { name: "Next" }))
    const field = await screen.findByLabelText("Second field")
    await waitFor(() => expect(field).toHaveFocus())
    // The first dialog's close must not pull the focus out of the second,
    // not even for a moment: a field validates when it loses the focus.
    await new Promise((resolve) => setTimeout(resolve, 20))
    expect(field).toHaveFocus()
    expect(blurs).toBe(0)
  })
})
