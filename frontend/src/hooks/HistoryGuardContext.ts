import { createContext, type RefObject } from "react"

export type HistoryGuard = (event: PopStateEvent) => void

export const HistoryGuardContext = createContext<RefObject<HistoryGuard | null> | null>(null)
