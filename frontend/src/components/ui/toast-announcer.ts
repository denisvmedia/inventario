import { announce } from "@/components/ui/live-announcer"

const TOAST = "[data-sonner-toast]"
// What a toast says: its title and description, and the labels of its
// buttons, so an action such as Undo is heard too. In the order shown.
const TOAST_WORDS = "[data-title], [data-description], [data-button]"

// A toast rendered from JSX of its own has none of these parts; all of its
// text is said then.
function toastText(item: Element): string {
  const parts = Array.from(item.querySelectorAll(TOAST_WORDS), (el) => el.textContent?.trim())
  const words = parts.filter(Boolean).join(" ")
  return words || (item.textContent?.trim() ?? "")
}

// announceToasts is the ref of Sonner's <section>: it has the LiveAnnouncer
// say every toast, and a toast whose text changes again, once the focus has
// settled (#3396). Sonner makes the section a polite live region of its own,
// which speaks at the moment the toast shows; when a dialog closes on the
// same save and moves the focus, VoiceOver drops the toast or the focus
// target. The section's region is turned off, so a toast is said once, by
// the announcer.
//
// Every toast goes through it, whatever its kind and whether or not the
// focus moves: the section is one region for all of them, and the call
// that shows a toast does not know where the focus goes next. A toast that
// comes without a focus move is said ANNOUNCE_SETTLE_MS later.
//
// The attribute stays on the section, set to "off": Radix keeps elements
// with aria-live readable while a modal dialog hides the rest of the page,
// so the toasts stay reachable (Alt+T, Tab) over a dialog.
export function announceToasts(section: HTMLElement | null): (() => void) | undefined {
  if (!section) return undefined
  section.setAttribute("aria-live", "off")
  const said = new WeakMap<Element, string>()
  const check = () => {
    for (const item of section.querySelectorAll(TOAST)) {
      if (item.getAttribute("data-removed") === "true") continue
      const text = toastText(item)
      if (!text || said.get(item) === text) continue
      said.set(item, text)
      announce(text)
    }
  }
  const observer = new MutationObserver(check)
  observer.observe(section, { childList: true, subtree: true, characterData: true })
  check()
  return () => observer.disconnect()
}
