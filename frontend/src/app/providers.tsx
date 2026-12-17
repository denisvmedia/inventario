import { useLayoutEffect, useRef, useState, type ReactNode } from "react"
import { QueryClientProvider } from "@tanstack/react-query"
import { ReactQueryDevtools } from "@tanstack/react-query-devtools"
import { BrowserRouter } from "react-router-dom"

import { ThemeProvider } from "@/components/theme-provider"
// Before BrowserRouter listens to popstate; see the module's listener.
import "@/components/ui/dialog-phone"
import { AuthProvider } from "@/features/auth/AuthContext"
import { HistoryGuardContext, type HistoryGuard } from "@/hooks/HistoryGuardContext"
import { DensityProvider } from "@/hooks/useDensity"
import { createQueryClient } from "@/lib/query-client"

interface ProvidersProps {
  children: ReactNode
}

// Mount inside BrowserRouter so this layout effect registers before the
// router's own history listener. A guard installed by a page alone can
// run too late: the router may have already unmounted the dirty form.
function HistoryGuardProvider({ children }: ProvidersProps) {
  const guard = useRef<HistoryGuard | null>(null)
  useLayoutEffect(() => {
    const onPop = (event: PopStateEvent) => guard.current?.onPop(event)
    window.addEventListener("popstate", onPop, true)
    return () => window.removeEventListener("popstate", onPop, true)
  }, [])
  return <HistoryGuardContext value={guard}>{children}</HistoryGuardContext>
}

// One place that wires every cross-cutting context the app needs.
// Provider order matters: BrowserRouter wraps AuthProvider so AuthProvider
// can use react-router's useNavigate to install the http client's
// router-aware redirect. AuthProvider in turn wraps the routes so every
// protected page has a non-empty <AuthContext>.
export function Providers({ children }: ProvidersProps) {
  // Lazy init: keep one QueryClient alive across re-renders without re-creating
  // it (which would drop the cache).
  const [queryClient] = useState(createQueryClient)
  return (
    <ThemeProvider defaultTheme="system" storageKey="inventario-theme">
      <DensityProvider defaultDensity="comfortable" storageKey="inventario-density">
        <QueryClientProvider client={queryClient}>
          <BrowserRouter>
            <HistoryGuardProvider>
              <AuthProvider>{children}</AuthProvider>
            </HistoryGuardProvider>
          </BrowserRouter>
          {/* The e2e stack turns the devtools off: their corner button
              covers what a production build shows there. */}
          {import.meta.env.DEV && import.meta.env.VITE_QUERY_DEVTOOLS !== "off" && (
            <ReactQueryDevtools initialIsOpen={false} />
          )}
        </QueryClientProvider>
      </DensityProvider>
    </ThemeProvider>
  )
}
