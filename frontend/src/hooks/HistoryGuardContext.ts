import { createContext, useContext, type RefObject } from "react"

export interface HistoryGuard {
  onPop: (event: PopStateEvent) => void
  guard: (leave: () => void) => void
}

export const HistoryGuardContext = createContext<RefObject<HistoryGuard | null> | null>(null)

// Menu commands do not produce a link click. Hold the entire action, including
// side effects such as remembering a new default group, until the editor agrees.
export function useGuardedAction() {
  const ref = useContext(HistoryGuardContext)
  return (action: () => void, afterConfirmation = action) => {
    const active = ref?.current
    if (active) active.guard(afterConfirmation)
    else action()
  }
}
