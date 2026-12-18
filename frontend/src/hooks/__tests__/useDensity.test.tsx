import { describe, expect, it, beforeEach } from "vitest"
import { act, render, renderHook } from "@testing-library/react"
import type { ReactNode } from "react"

import { DensityProvider, useDensity } from "@/hooks/useDensity"

beforeEach(() => {
  window.localStorage.clear()
  document.documentElement.removeAttribute("data-density")
  document.documentElement.style.removeProperty("font-size")
})

const rootFontSize = () => document.documentElement.style.fontSize

function makeWrapper(storageKey = "test-density") {
  return function DensityWrapper({ children }: { children: ReactNode }) {
    return <DensityProvider storageKey={storageKey}>{children}</DensityProvider>
  }
}

describe("useDensity", () => {
  it("defaults to comfortable and writes data-density on <html>", () => {
    render(<DensityProvider>{null}</DensityProvider>)
    expect(document.documentElement.getAttribute("data-density")).toBe("comfortable")
  })

  it("setDensity persists the choice in localStorage and updates the attribute", () => {
    const { result } = renderHook(() => useDensity(), { wrapper: makeWrapper("test-density") })
    act(() => result.current.setDensity("compact"))
    expect(result.current.density).toBe("compact")
    expect(document.documentElement.getAttribute("data-density")).toBe("compact")
    expect(window.localStorage.getItem("test-density")).toBe("compact")
  })

  it("rehydrates from localStorage on mount", () => {
    window.localStorage.setItem("test-density", "cozy")
    const { result } = renderHook(() => useDensity(), { wrapper: makeWrapper("test-density") })
    expect(result.current.density).toBe("cozy")
    expect(document.documentElement.getAttribute("data-density")).toBe("cozy")
  })

  it("ignores garbage in localStorage and falls back to the default", () => {
    window.localStorage.setItem("test-density", "ultra-tight")
    const { result } = renderHook(() => useDensity(), { wrapper: makeWrapper("test-density") })
    expect(result.current.density).toBe("comfortable")
    expect(rootFontSize()).toBe("100%")
  })

  // 16px, 15px and 14px at the browser's default text size.
  it.each([
    ["comfortable", "100%"],
    ["cozy", "93.75%"],
    ["compact", "87.5%"],
  ] as const)("a stored %s sets the root font size to %s on mount", (density, size) => {
    window.localStorage.setItem("test-density", density)
    render(<DensityProvider storageKey="test-density">{null}</DensityProvider>)
    expect(rootFontSize()).toBe(size)
  })

  it("setDensity changes the root font size", () => {
    const { result } = renderHook(() => useDensity(), { wrapper: makeWrapper("test-density") })
    expect(rootFontSize()).toBe("100%")
    act(() => result.current.setDensity("compact"))
    expect(rootFontSize()).toBe("87.5%")
    act(() => result.current.setDensity("cozy"))
    expect(rootFontSize()).toBe("93.75%")
    act(() => result.current.setDensity("comfortable"))
    expect(rootFontSize()).toBe("100%")
  })

  it("follows a density chosen in another tab", () => {
    renderHook(() => useDensity(), { wrapper: makeWrapper("test-density") })
    act(() => {
      window.localStorage.setItem("test-density", "compact")
      window.dispatchEvent(
        new StorageEvent("storage", {
          key: "test-density",
          newValue: "compact",
          storageArea: window.localStorage,
        })
      )
    })
    expect(document.documentElement.getAttribute("data-density")).toBe("compact")
    expect(rootFontSize()).toBe("87.5%")
  })
})
