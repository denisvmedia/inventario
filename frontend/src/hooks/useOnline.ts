import { useSyncExternalStore } from "react"
import { onlineManager } from "@tanstack/react-query"

// Whether TanStack Query takes the browser to be online. While it does not,
// queries and mutations wait instead of running, so an action that starts one
// is better disabled.
export function useOnline(): boolean {
  return useSyncExternalStore(
    (onChange) => onlineManager.subscribe(onChange),
    () => onlineManager.isOnline(),
    () => true
  )
}
