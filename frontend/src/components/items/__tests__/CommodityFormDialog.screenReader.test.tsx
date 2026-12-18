import { describe, expect, it, vi } from "vitest"
import { fireEvent, screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { CommodityFormDialog } from "@/components/items/CommodityFormDialog"
import { renderWithProviders } from "@/test/render"
import { pickRadixSelect } from "@/test/radix"

// What a screen reader gets from the Add item dialog: field errors read with
// their field, never as alerts (#3397), and a step change that names the new
// step (#3398).

const areas = [{ id: "a1", name: "Garage", location_id: "l1" }]
const locations = [{ id: "l1", name: "Home" }]

type User = ReturnType<typeof userEvent.setup>

function renderCreate(onSubmit = vi.fn().mockResolvedValue({ id: "new-item" })) {
  renderWithProviders({
    children: (
      <CommodityFormDialog
        open
        onOpenChange={() => {}}
        mode="create"
        areas={areas}
        locations={locations}
        defaultCurrency="USD"
        onSubmit={onSubmit}
      />
    ),
  })
  return onSubmit
}

async function fillManually(user: User) {
  await screen.findByTestId("commodity-form-ai-step")
  await user.click(screen.getByTestId("commodity-form-ai-fill-manually"))
  return screen.findByLabelText(/^Name$/i)
}

async function fillBasics(user: User) {
  await user.type(await screen.findByLabelText(/^Name$/i), "Kettle")
  await pickRadixSelect(user, /^Type$/i, { optionLabel: /^Other$/i })
}

function dialog() {
  return screen.getByTestId("commodity-form-dialog")
}

describe("CommodityFormDialog for screen readers", () => {
  describe("field errors (#3397)", () => {
    it("links an error shown on blur to its field and does not announce it", async () => {
      const user = userEvent.setup()
      renderCreate()
      const name = await fillManually(user)
      await user.click(name)
      await user.tab()
      await waitFor(() => expect(name).toHaveAttribute("aria-invalid", "true"))
      expect(name).toHaveAccessibleDescription("Name is required.")
      expect(within(dialog()).queryAllByRole("alert")).toHaveLength(0)
    })

    it("puts the focus on the first field with an error on Add item, read with its error", async () => {
      const user = userEvent.setup()
      const onSubmit = renderCreate()
      const name = await fillManually(user)
      await user.click(screen.getByTestId("commodity-form-submit"))
      await waitFor(() => expect(name).toHaveFocus())
      expect(name).toHaveAttribute("aria-invalid", "true")
      expect(name).toHaveAccessibleDescription("Name is required.")
      const type = screen.getByLabelText(/^Type$/i)
      expect(type).toHaveAccessibleDescription("Pick a type.")
      expect(within(dialog()).queryAllByRole("alert")).toHaveLength(0)
      expect(onSubmit).not.toHaveBeenCalled()
    })

    it("puts the focus on the type picker when it is the first field with an error", async () => {
      const user = userEvent.setup()
      renderCreate()
      const name = await fillManually(user)
      await user.type(name, "Kettle")
      await user.click(screen.getByTestId("commodity-form-submit"))
      const type = screen.getByLabelText(/^Type$/i)
      await waitFor(() => expect(type).toHaveFocus())
      expect(type).toHaveAccessibleDescription("Pick a type.")
    })

    it("puts the focus on the first field with an error on Continue", async () => {
      const user = userEvent.setup()
      renderCreate()
      const name = await fillManually(user)
      await user.click(screen.getByTestId("commodity-form-next"))
      await waitFor(() => expect(name).toHaveFocus())
      expect(name).toHaveAccessibleDescription("Name is required.")
      expect(screen.getByTestId("commodity-form-step")).toHaveTextContent("Step 1 of 5 — Basics")
    })

    it("opens the step that holds the error and focuses its field", async () => {
      const user = userEvent.setup()
      const onSubmit = renderCreate()
      await fillManually(user)
      await fillBasics(user)
      await user.click(screen.getByTestId("commodity-form-next"))
      fireEvent.change(await screen.findByLabelText(/Purchase date/i), {
        target: { value: "2999-01-01" },
      })
      await user.click(screen.getByRole("button", { name: /back/i }))
      await screen.findByLabelText(/^Name$/i)

      await user.click(screen.getByTestId("commodity-form-submit"))
      const date = await screen.findByLabelText(/Purchase date/i)
      await waitFor(() => expect(date).toHaveFocus())
      expect(date).toHaveAccessibleDescription("Purchase date cannot be in the future.")
      expect(onSubmit).not.toHaveBeenCalled()
    })

    it("links a URL row's error to the row", async () => {
      const user = userEvent.setup()
      renderCreate()
      await fillManually(user)
      const row = screen.getByTestId("commodity-urls-row-0")
      await user.type(row, "ftp://example.com")
      await user.tab()
      await waitFor(() => expect(row).toHaveAttribute("aria-invalid", "true"))
      expect(row).toHaveAccessibleDescription("Enter a valid URL (e.g. https://example.com).")
      expect(within(dialog()).queryAllByRole("alert")).toHaveLength(0)
    })
  })

  describe("step changes (#3398)", () => {
    it("moves the focus to the line that names the new step on Continue, Back and the stepper", async () => {
      const user = userEvent.setup()
      renderCreate()
      await fillManually(user)
      await fillBasics(user)
      const stepLine = screen.getByTestId("commodity-form-step")
      expect(stepLine).toHaveAttribute("tabindex", "-1")
      // Opening Basics from the scan leaves the focus where it was put.
      expect(stepLine).not.toHaveFocus()

      await user.click(screen.getByTestId("commodity-form-next"))
      await screen.findByLabelText(/Purchase date/i)
      expect(stepLine).toHaveTextContent("Step 2 of 5 — Purchase")
      expect(stepLine).toHaveFocus()

      await user.click(screen.getByTestId("commodity-form-next"))
      await screen.findByTestId("commodity-form-warranty-step")
      expect(stepLine).toHaveTextContent("Step 3 of 5 — Warranty")
      expect(stepLine).toHaveFocus()

      await user.click(screen.getByRole("button", { name: /back/i }))
      await screen.findByLabelText(/Purchase date/i)
      expect(stepLine).toHaveTextContent("Step 2 of 5 — Purchase")
      expect(stepLine).toHaveFocus()

      const stepper = screen.getByRole("list", { name: /form steps/i })
      await user.click(within(stepper).getByRole("button", { name: "Basics" }))
      await screen.findByLabelText(/^Name$/i)
      expect(within(stepper).getByRole("button", { name: "Basics" })).toHaveAttribute(
        "aria-current",
        "step"
      )
      expect(stepLine).toHaveTextContent("Step 1 of 5 — Basics")
      expect(stepLine).toHaveFocus()
    })

    it("moves the focus to the step line on the last step, where Continue is gone", async () => {
      const user = userEvent.setup()
      renderCreate()
      await fillManually(user)
      await fillBasics(user)
      for (const shown of ["purchase", "warranty", "extras"]) {
        await user.click(screen.getByTestId("commodity-form-next"))
        await screen.findByTestId(`commodity-form-${shown}-step`)
      }
      await user.click(screen.getByTestId("commodity-form-next"))
      await screen.findByTestId("commodity-form-files-step")
      expect(screen.queryByTestId("commodity-form-next")).toBeNull()
      const stepLine = screen.getByTestId("commodity-form-step")
      expect(stepLine).toHaveTextContent("Step 5 of 5 — Files")
      expect(stepLine).toHaveFocus()
    })
  })
})
