import { useEffect, useState } from "react"

// How long the focus has to stay where it is before a message is said. A
// dialog that closes gives the focus back after its exit animation, and the
// focus recovery may then move it once more, to the page heading.
export const ANNOUNCE_SETTLE_MS = 500
// The longest the first waiting message waits for the focus to settle.
export const ANNOUNCE_MAX_WAIT_MS = 3000
// How long a message stays in the region once it is there. A screen reader
// says it after what it is saying already, the new focus target, and reads
// it from the region then.
export const ANNOUNCE_KEEP_MS = 7000

type Listener = (message: string) => void
const listeners = new Set<Listener>()

// announce has the mounted LiveAnnouncer say `message`, politely, once the
// focus has settled. Without a mounted announcer it does nothing.
export function announce(message: string): void {
  const text = message.replace(/\s+/g, " ").trim()
  if (!text) return
  for (const listener of listeners) listener(text)
}

function focusIsLost(): boolean {
  const active = document.activeElement
  return !active || active === document.body
}

interface Said {
  id: number
  text: string
}

// LiveAnnouncer is the polite live region the app speaks through (#3396).
// It is on the page before anything is said in it, which a screen reader
// needs to notice a change, and each message is a node of its own, so the
// same message twice in a row is said twice.
//
// A message said at the moment the focus moves, as when a dialog closes on
// a save and shows a toast, is lost: VoiceOver says the new focus target
// and drops one of the two. A message waits here until the focus has stayed
// put for ANNOUNCE_SETTLE_MS, so it is queued behind what the focus move
// makes the screen reader say. A focus on <body> is about to be placed (a
// form gives it back to the button it locked while saving, the focus
// recovery moves it to the page heading), so the wait goes on while it is
// there. No message waits longer than ANNOUNCE_MAX_WAIT_MS.
//
// The region keeps its aria-live attribute: Radix hides everything outside
// an open modal dialog from screen readers, apart from the elements that
// carry one, so the region speaks over a dialog too.
export function LiveAnnouncer() {
  const [said, setSaid] = useState<Said[]>([])

  useEffect(() => {
    let waiting: string[] = []
    let lastId = 0
    let settleTimer: ReturnType<typeof setTimeout> | undefined
    let deadline: ReturnType<typeof setTimeout> | undefined
    const removals = new Set<ReturnType<typeof setTimeout>>()

    const stopWatching = () => {
      clearTimeout(settleTimer)
      clearTimeout(deadline)
      settleTimer = undefined
      deadline = undefined
      document.removeEventListener("focusin", onFocusMove, true)
      document.removeEventListener("focusout", onFocusMove, true)
    }
    const say = () => {
      stopWatching()
      const batch = waiting.map((text) => ({ id: ++lastId, text }))
      waiting = []
      if (batch.length === 0) return
      setSaid((current) => [...current, ...batch])
      const ids = new Set(batch.map((m) => m.id))
      const removal = setTimeout(() => {
        removals.delete(removal)
        setSaid((current) => current.filter((m) => !ids.has(m.id)))
      }, ANNOUNCE_KEEP_MS)
      removals.add(removal)
    }
    const settle = () => {
      clearTimeout(settleTimer)
      settleTimer = setTimeout(() => {
        if (focusIsLost()) settle()
        else say()
      }, ANNOUNCE_SETTLE_MS)
    }
    function onFocusMove() {
      settle()
    }
    const receive = (text: string) => {
      if (waiting.length === 0) {
        document.addEventListener("focusin", onFocusMove, true)
        document.addEventListener("focusout", onFocusMove, true)
        deadline = setTimeout(say, ANNOUNCE_MAX_WAIT_MS)
      }
      waiting.push(text)
      settle()
    }

    listeners.add(receive)
    return () => {
      listeners.delete(receive)
      stopWatching()
      for (const removal of removals) clearTimeout(removal)
    }
  }, [])

  return (
    <div
      role="log"
      aria-live="polite"
      aria-relevant="additions"
      className="sr-only"
      data-testid="live-announcer"
    >
      {said.map((m) => (
        <p key={m.id}>{m.text}</p>
      ))}
    </div>
  )
}
