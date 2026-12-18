import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useLayoutEffect,
  useMemo,
  useState,
  type ReactNode,
} from "react"

export type Density = "comfortable" | "cozy" | "compact"
export const DENSITIES: Density[] = ["comfortable", "cozy", "compact"]

// The root font size of each density. Everything sized in rem (text,
// spacing, controls, icons) follows it, so Cozy and Compact scale the whole
// interface down. With the browser's default 16px text size these are 16px,
// 15px and 14px. Percentages rather than pixels keep a larger text size set
// in the browser in effect.
export const DENSITY_ROOT_FONT_SIZE: Record<Density, string> = {
  comfortable: "100%",
  cozy: "93.75%",
  compact: "87.5%",
}

interface DensityContextValue {
  density: Density
  setDensity: (next: Density) => void
}

const DensityContext = createContext<DensityContextValue | undefined>(undefined)

interface DensityProviderProps {
  children: ReactNode
  defaultDensity?: Density
  storageKey?: string
}

function isDensity(value: string | null): value is Density {
  return value !== null && (DENSITIES as string[]).includes(value)
}

// DensityProvider sets the root font size of the chosen density on <html>
// and mirrors the value into a `data-density` attribute there, so CSS can
// tune a surface further with [data-density="compact"]. The choice is kept
// per device in localStorage with the same contract as the theme provider:
// rehydrate on mount, follow other tabs through the `storage` event, and
// write through `setDensity`.
export function DensityProvider({
  children,
  defaultDensity = "comfortable",
  storageKey = "inventario-density",
}: DensityProviderProps) {
  const [density, setDensityState] = useState<Density>(() => {
    if (typeof window === "undefined") return defaultDensity
    const stored = window.localStorage.getItem(storageKey)
    return isDensity(stored) ? stored : defaultDensity
  })

  // A layout effect runs before the browser paints the first render, so a
  // stored Compact never shows a frame at the default size.
  useLayoutEffect(() => {
    const root = window.document.documentElement
    root.setAttribute("data-density", density)
    root.style.fontSize = DENSITY_ROOT_FONT_SIZE[density]
  }, [density])

  // Cross-tab sync — same shape as the theme provider's storage listener.
  useEffect(() => {
    const onStorage = (event: StorageEvent) => {
      if (event.storageArea !== window.localStorage) return
      if (event.key !== storageKey) return
      if (isDensity(event.newValue)) {
        setDensityState(event.newValue)
        return
      }
      setDensityState(defaultDensity)
    }
    window.addEventListener("storage", onStorage)
    return () => window.removeEventListener("storage", onStorage)
  }, [storageKey, defaultDensity])

  const setDensity = useCallback(
    (next: Density) => {
      window.localStorage.setItem(storageKey, next)
      setDensityState(next)
    },
    [storageKey]
  )

  const value = useMemo(() => ({ density, setDensity }), [density, setDensity])
  return <DensityContext.Provider value={value}>{children}</DensityContext.Provider>
}

export function useDensity(): DensityContextValue {
  const ctx = useContext(DensityContext)
  if (!ctx) throw new Error("useDensity must be used within a DensityProvider")
  return ctx
}
