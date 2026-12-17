import { describe, expect, it } from "vitest"
import { render, screen } from "@testing-library/react"

import { Input } from "@/components/ui/input"
import { NativeSelect } from "@/components/ui/native-select"
import { Select, SelectTrigger } from "@/components/ui/select"
import { Textarea } from "@/components/ui/textarea"

describe("Editable field surfaces", () => {
  it("uses a common boundary, fill and focus indicator for all shared controls", () => {
    render(
      <>
        <Input aria-label="Name" />
        <Input type="number" aria-label="Value" aria-invalid />
        <Textarea aria-label="Notes" />
        <Select>
          <SelectTrigger aria-label="Location" />
        </Select>
        <NativeSelect aria-label="Area" />
      </>
    )
    for (const name of ["Name", "Value", "Notes", "Location", "Area"]) {
      expect(screen.getByLabelText(name)).toHaveClass(
        "bg-field",
        "border-field-border",
        "focus-visible:ring-ring",
        "aria-invalid:border-destructive",
        "disabled:bg-muted"
      )
    }
  })

  it("distinguishes read-only values and disabled controls even without placeholders", () => {
    render(
      <>
        <Input aria-label="Name" readOnly value="Desk" />
        <Textarea aria-label="Notes" readOnly value="Study" />
        <Input aria-label="Price" disabled />
      </>
    )
    for (const name of ["Name", "Notes"]) {
      expect(screen.getByLabelText(name)).toHaveClass(
        "read-only:bg-muted",
        "read-only:border-dashed"
      )
    }
    expect(screen.getByLabelText("Price")).toHaveClass(
      "disabled:border-solid",
      "disabled:opacity-50"
    )
  })
})
