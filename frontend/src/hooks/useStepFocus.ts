import { useCallback, useLayoutEffect, useRef, type RefObject } from "react"

const NONE = Symbol("no step requested")

// useStepFocus moves the focus to the element that names a wizard's current
// step, such as "Step 2 of 5 — Purchase", when the person changes the step
// with Continue, Next, Back or the step list. A screen reader reads the new
// step out, and the next Tab goes on into the step from its first field.
//
// The focus announces the change, not a live region: every screen reader
// reads the element that takes the focus, while VoiceOver drops a live
// region that speaks as the focus moves, and the focus moves whenever the
// pressed button leaves with its step.
//
// The element is a starting point, not a control. It takes tabIndex={-1}
// and `outline-none`, as a page heading that takes the focus does
// (focus-recovery.ts).
//
// It returns the ref for that element and `request`. Call `request(next)`
// right before the step changes to `next`. A step change nobody requested,
// such as a failed check that opens the step with the error, leaves the
// focus to the code that made it.
export function useStepFocus<T extends HTMLElement, S>(
  step: S
): [ref: RefObject<T | null>, request: (next: S) => void] {
  const ref = useRef<T>(null)
  const requested = useRef<S | typeof NONE>(NONE)
  // A layout effect moves the focus in the task that swapped the step, so
  // the focus recovery never sees it dropped by the button that left.
  useLayoutEffect(() => {
    const wanted = requested.current
    requested.current = NONE
    if (wanted === NONE || !Object.is(wanted, step)) return
    ref.current?.focus()
  }, [step])
  const request = useCallback((next: S) => {
    requested.current = next
  }, [])
  return [ref, request]
}
