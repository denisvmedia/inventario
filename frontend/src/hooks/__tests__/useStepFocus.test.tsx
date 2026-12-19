import { useState } from "react"
import { describe, expect, it } from "vitest"
import { render, screen } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { useStepFocus } from "@/hooks/useStepFocus"

// A two-step wizard: Next and Back ask for the focus, Jump changes the step
// without asking, and Ask asks for a step it does not open.
function Wizard() {
  const [step, setStep] = useState(1)
  const [stepNameRef, requestFocus] = useStepFocus<HTMLParagraphElement, number>(step)
  return (
    <div>
      <p ref={stepNameRef} tabIndex={-1} data-testid="step-name">
        Step {step} of 2
      </p>
      <button
        type="button"
        onClick={() => {
          requestFocus(2)
          setStep(2)
        }}
      >
        Next
      </button>
      <button
        type="button"
        onClick={() => {
          requestFocus(1)
          setStep(1)
        }}
      >
        Back
      </button>
      <button type="button" onClick={() => setStep(step === 1 ? 2 : 1)}>
        Jump
      </button>
      <button type="button" onClick={() => requestFocus(1)}>
        Ask
      </button>
    </div>
  )
}

describe("useStepFocus", () => {
  it("moves the focus to the step name on a requested step change", async () => {
    const user = userEvent.setup()
    render(<Wizard />)
    const name = screen.getByTestId("step-name")
    expect(name).not.toHaveFocus()

    await user.click(screen.getByRole("button", { name: "Next" }))
    expect(name).toHaveTextContent("Step 2 of 2")
    expect(name).toHaveFocus()

    await user.click(screen.getByRole("button", { name: "Back" }))
    expect(name).toHaveTextContent("Step 1 of 2")
    expect(name).toHaveFocus()
  })

  it("leaves the focus alone on a step change nobody requested", async () => {
    const user = userEvent.setup()
    render(<Wizard />)
    const jump = screen.getByRole("button", { name: "Jump" })
    await user.click(jump)
    expect(screen.getByTestId("step-name")).toHaveTextContent("Step 2 of 2")
    expect(jump).toHaveFocus()
  })

  it("forgets a request for a step that did not open", async () => {
    const user = userEvent.setup()
    render(<Wizard />)
    // Step 1 is shown already: the request changes nothing and is dropped
    // with the next step change, so a later Jump back to step 1 keeps the
    // focus on Jump.
    await user.click(screen.getByRole("button", { name: "Ask" }))
    const jump = screen.getByRole("button", { name: "Jump" })
    await user.click(jump)
    await user.click(jump)
    expect(screen.getByTestId("step-name")).toHaveTextContent("Step 1 of 2")
    expect(jump).toHaveFocus()
  })
})
