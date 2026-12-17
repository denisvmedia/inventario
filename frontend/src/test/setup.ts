import "@testing-library/jest-dom/vitest"
import { afterAll, afterEach, beforeAll, beforeEach, expect, vi } from "vitest"
import { cleanup, configure } from "@testing-library/react"
import { toHaveNoViolations } from "jest-axe"

import { resetGlobalMockSpies } from "./global-mocks"
import { installNodeFormDataFetch } from "./node-form-data"
import { server } from "./server"
import { I18N_NAMESPACES, i18next, initI18n } from "@/i18n"
import { markBootRefreshAttemptedForTests } from "@/features/auth/bootRefresh"
import { forgetSavedSelectionsForTests } from "@/features/commodities/selection"

expect.extend(toHaveNoViolations)

// findBy*/waitFor carry their own 1s budget, separate from the 15s
// testTimeout vitest.config.ts sets. That 1s is what the heaviest renders
// exceed under forks-pool contention — the same contention the config
// comment describes — so a test that is waiting for a render, not for a
// missing element, reports a timeout instead of the assertion it was about
// to make. A wrong assertion still fails; it takes 5s to say so, and only
// for the tests that actually wait.
configure({ asyncUtilTimeout: 5000 })

// Quiet sonner globally for the test suite. The real `<Toaster />` portals
// into document.body and the toast queue persists across renders — both
// would leak DOM and force per-test cleanup gymnastics. The mock keeps
// the same export shape so component imports compile, but `<Toaster />`
// renders nothing and `toast.*` functions are no-ops returning a stub id.
// Tests that want to assert toast behavior (see useAppToast.test.tsx) call
// vi.mock("sonner", ...) again locally with their own spies — vi.mock
// hoists per-file so the local mock wins.
// zxcvbn-ts ships ~500 KB of dictionary data and lazy-loads it via dynamic
// import on first use. Mocking it globally keeps the auth-form tests fast
// and deterministic — the per-component meter test still re-mocks locally
// (vi.mock hoists per file) when it needs to assert behavior end-to-end.
vi.mock("@zxcvbn-ts/core", async () => {
  const { zxcvbnSpies } = await import("./global-mocks")
  // v4 scores via a ZxcvbnFactory instance (the global zxcvbn()/zxcvbnOptions
  // singletons were removed); the constructor accepts the dictionary options
  // and check() returns the result.
  return {
    ZxcvbnFactory: class {
      constructor(...args: unknown[]) {
        zxcvbnSpies.factory(...args)
      }
      check(...args: unknown[]) {
        return zxcvbnSpies.check(...args)
      }
    },
  }
})
vi.mock("@zxcvbn-ts/language-common", () => ({
  adjacencyGraphs: {},
  dictionary: {},
}))
vi.mock("@zxcvbn-ts/language-en", () => ({
  dictionary: {},
}))

// sonner and zxcvbn are mocked for the whole suite. The spies live in
// test/global-mocks so a test can assert on them without re-mocking the
// module locally — see that file for why a local mock is a problem here.
vi.mock("sonner", async () => {
  const { toastSpies } = await import("./global-mocks")
  return {
    Toaster: () => null,
    toast: Object.assign(toastSpies.base, {
      success: toastSpies.success,
      error: toastSpies.error,
      info: toastSpies.info,
      warning: toastSpies.warning,
      message: toastSpies.message,
      promise: toastSpies.promise,
      dismiss: toastSpies.dismiss,
      loading: toastSpies.loading,
      custom: toastSpies.custom,
      getToasts: toastSpies.getToasts,
    }),
  }
})

// Stub `matchMedia` as a static "no" answer with no listeners, so any code
// that probes it during tests gets a stable result; individual tests can
// still vi.spyOn(window, "matchMedia") to override. Older JSDOM had no
// `matchMedia`; JSDOM 31.2 ships one that evaluates queries against its
// 1024px-wide window, so `(min-width: 1024px)` matched and narrow-screen
// layouts were never rendered. The stub replaces it either way.
{
  Object.defineProperty(window, "matchMedia", {
    configurable: true,
    writable: true,
    value: vi.fn().mockImplementation((query: string) => ({
      matches: false,
      media: query,
      onchange: null,
      addListener: vi.fn(),
      removeListener: vi.fn(),
      addEventListener: vi.fn(),
      removeEventListener: vi.fn(),
      dispatchEvent: vi.fn(),
    })),
  })
}

// pdfjs-dist references DOMMatrix at module load (canvas API). JSDOM
// doesn't ship with it, so any test that pulls the file detail sheet
// transitively imports the PDF viewer and crashes on the missing
// global. Stubbed on globalThis with a no-op identity so the import
// resolves; tests that actually render PDFs would mock pdfjs-dist
// directly.
if (typeof (globalThis as { DOMMatrix?: unknown }).DOMMatrix === "undefined") {
  ;(globalThis as { DOMMatrix?: unknown }).DOMMatrix = class DOMMatrixStub {
    constructor() {}
  }
}

// JSDOM doesn't ship with ResizeObserver either; radix-ui primitives
// (Checkbox via @radix-ui/react-use-size) call into it during layout.
// Stub it as a no-op so tests that mount those primitives don't crash.
class ResizeObserverStub {
  observe(): void {}
  unobserve(): void {}
  disconnect(): void {}
}
if (typeof window.ResizeObserver === "undefined") {
  ;(window as unknown as { ResizeObserver: typeof ResizeObserverStub }).ResizeObserver =
    ResizeObserverStub
}
if (typeof globalThis.ResizeObserver === "undefined") {
  ;(globalThis as unknown as { ResizeObserver: typeof ResizeObserverStub }).ResizeObserver =
    ResizeObserverStub
}

// JSDOM doesn't ship Element.scrollIntoView; cmdk (used by the command
// palette, the icon picker popover, and the currency combobox) invokes it
// on the active option whenever the popover opens, which crashes those
// surfaces under tests. Stub as a no-op.
if (!Element.prototype.scrollIntoView) {
  Element.prototype.scrollIntoView = function scrollIntoView() {}
}
// Same JSDOM gap for the pointer-capture trio Radix touches when its
// Popover/Dropdown root mounts on touch-style events.
if (!Element.prototype.hasPointerCapture) {
  Element.prototype.hasPointerCapture = function hasPointerCapture() {
    return false
  }
}
if (!Element.prototype.setPointerCapture) {
  Element.prototype.setPointerCapture = function setPointerCapture() {}
}
if (!Element.prototype.releasePointerCapture) {
  Element.prototype.releasePointerCapture = function releasePointerCapture() {}
}

// jsdom moves focus off an element that stops being focusable on its next
// rendering update, and it runs those updates, animation frames included, on
// one interval it starts through the global setInterval. Under fake timers
// that is the fake one: vi.useRealTimers() drops it while jsdom still holds
// its handle, so jsdom never starts another interval and no animation frame
// runs again in that environment. The shared-env project shares it with every
// later file in the worker. Vitest fakes requestAnimationFrame itself, so the
// focus fixup is the only way onto the fake clock, and it is skipped there.
// test/__tests__/fake-timers.test.ts fails if this hook stops being called.
type FocusFixup = (() => void) & { skipsFakeTimers?: true }
const jsdomWindow = (globalThis as { jsdom?: { window: { _requestFocusFixup?: FocusFixup } } })
  .jsdom?.window
const requestFocusFixup = jsdomWindow?._requestFocusFixup
if (jsdomWindow && requestFocusFixup && !requestFocusFixup.skipsFakeTimers) {
  jsdomWindow._requestFocusFixup = Object.assign(
    () => {
      if (!vi.isFakeTimers()) requestFocusFixup()
    },
    { skipsFakeTimers: true as const }
  )
}

// The i18n instance is shared by every file in a worker. A namespace taken
// out of options.ns (removeResourceBundle does that) is never loaded again in
// any language, so a later file reads the en fallback. Put it back and fail in
// the file that took it out: a test's own teardown runs after afterEach, so
// the check runs again once the file is done.
function expectI18nNamespacesIntact() {
  const namespaces = i18next.options.ns
  if (!Array.isArray(namespaces)) return
  const lost = I18N_NAMESPACES.filter((ns) => !namespaces.includes(ns))
  if (lost.length === 0) return
  namespaces.push(...lost)
  throw new Error(
    `A test in this file took ${lost.join(", ")} out of i18next.options.ns. ` +
      `Change the language with i18next.changeLanguage() and leave the shared bundles alone.`
  )
}

// Boot i18n once for the whole suite. The en bundle is already in memory
// (statically imported by i18next.config.ts), so this resolves in a single
// microtask and every useTranslation() in test render returns real strings
// instead of the bare keys.
//
// installNodeFormDataFetch wraps the fetch msw just patched, so uploads reach
// the handlers with their files intact (see node-form-data.ts).
let restoreFetch: () => void = () => {}
beforeAll(async () => {
  await initI18n({ lng: "en" })
  server.listen({ onUnhandledFrame: "error" })
  restoreFetch = installNodeFormDataFetch()
})
// Default the OAuth-callback boot-refresh (#1394) into the "already attempted"
// state for every test. Without this stamp, every test that mounts
// <AuthProvider> with no access token would fire a speculative POST
// /auth/refresh on mount, and MSW's `onUnhandledFrame: "error"` would
// surface as a test failure unless every test added a handler. Tests that
// specifically exercise the boot-refresh path import
// `__resetBootRefreshForTests` from features/auth/bootRefresh and reset the
// flag in their own `beforeEach`.
beforeEach(() => {
  markBootRefreshAttemptedForTests()
})
afterEach(() => {
  cleanup()
  server.resetHandlers()
  // The shared mocks live for the whole worker, so their call history has to
  // be dropped per test rather than per file.
  resetGlobalMockSpies()
  // ThemeProvider writes `light`/`dark` classes on <html>, DensityProvider
  // writes `data-density`. RTL's cleanup() unmounts the React tree but
  // doesn't revert these mutations, so without an explicit reset the next
  // test would observe whatever the previous test ended on. Order-of-tests
  // dependence is exactly what cross-suite stability is supposed to rule
  // out — reset both here. Test storage keys also get cleared so any
  // localStorage-driven rehydration (theme, density, sidebar cookie) starts
  // from a known baseline.
  document.documentElement.classList.remove("light", "dark")
  document.documentElement.removeAttribute("data-density")
  window.localStorage.clear()
  // The item list keeps a selection by the location key of its history
  // entry, and every MemoryRouter starts on the key "default".
  forgetSavedSelectionsForTests()
  expectI18nNamespacesIntact()
})
afterAll(() => {
  restoreFetch()
  server.close()
  expectI18nNamespacesIntact()
})
