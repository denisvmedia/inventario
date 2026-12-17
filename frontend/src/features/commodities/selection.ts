import { useCallback, useEffect, useMemo, useState } from "react"

import type { CommoditySelection } from "./api"

// The items the list query matched when the user chose "all matching": how
// many, and the list's selection digest of their ids.
interface Matching {
  total: number
  digest: string
}

// SelectionVersion names one selection the user made: every change the user
// makes gives a new one, and the outcome of a bulk request (settle) keeps
// it. A request sent for a selection can so tell whether the user changed
// the selection since, and every request sent for the same one, even when
// they overlap, still applies its own outcome.
export type SelectionVersion = symbol

// The list a selection was made in: its query, its page and, with memory,
// its history entry.
interface Place {
  queryKey: string
  pageKey: string
  entry?: string
}

interface SelectionState extends Place {
  ids: ReadonlySet<string>
  // Every item the list query matches, on every page, as it was then.
  matching: Matching | null
  version: SelectionVersion
  // Brought back on a return to the list, and not yet checked against the
  // items the list holds now.
  restored: boolean
}

function next(
  place: Place,
  ids: Iterable<string>,
  matching: Matching | null,
  version: SelectionVersion = Symbol("selection")
): SelectionState {
  const { queryKey, pageKey, entry } = place
  return { queryKey, pageKey, entry, ids: new Set(ids), matching, version, restored: false }
}

// The ids the user leaves selected in a selection brought back are checked
// against the list too, once it has loaded: the rows they picked from may
// be the ones the list showed before the user left.
function changed(
  s: SelectionState,
  ids: Iterable<string>,
  version?: SelectionVersion
): SelectionState {
  const state = next(s, ids, null, version)
  return { ...state, restored: s.restored && state.ids.size > 0 }
}

// The selections of the lists the user left, by the list's history entry
// (its location key), so a return to the entry brings its selection back.
// They live in memory until the app loads again, as on a reload. A list
// opened again from a link has a new entry and starts without one. The
// oldest go first.
const savedSelections = new Map<string, SelectionState>()
const SAVED_SELECTIONS = 20

function saveSelection(entry: string, state: SelectionState) {
  savedSelections.delete(entry)
  if (state.ids.size === 0 && !state.matching) return
  savedSelections.set(entry, state)
  while (savedSelections.size > SAVED_SELECTIONS) {
    savedSelections.delete(savedSelections.keys().next().value as string)
  }
}

function savedSelection(place: Place): SelectionState | null {
  const saved = place.entry === undefined ? undefined : savedSelections.get(place.entry)
  if (!saved || saved.queryKey !== place.queryKey || saved.pageKey !== place.pageKey) return null
  return { ...saved, version: Symbol("selection"), restored: true }
}

/** Forgets the saved selections. Tests reuse location keys from test to test. */
export function forgetSavedSelectionsForTests() {
  savedSelections.clear()
}

// What the list holds once it has loaded: the items of the page shown, how
// many items the query matches and their selection digest.
interface ListHolding {
  commodities: readonly { id?: string }[]
  total: number
  selectionDigest: string
}

export interface SelectionMemory {
  /**
   * The list's history entry, its location key. A selection made there comes
   * back when the user returns to the entry, as Back from an item's page does.
   */
  entry: string
  /**
   * True when the router replaced the list's history entry with this one, as
   * a new page does: the selection moves to it. An entry reached another way,
   * by a link or by Back, has a selection of its own, or none.
   */
  replaced?: boolean
  /** What the list holds; undefined while it loads. */
  holding?: ListHolding
}

export interface CommoditySelectionControls {
  /** True after "Select all N matching". */
  allMatching: boolean
  /** The ids picked one by one or a page at a time. Empty when allMatching. */
  ids: ReadonlySet<string>
  /** The rows of a page to render as checked. */
  checkedOn: (pageIds: string[]) => ReadonlySet<string>
  /** How many items the selection holds. */
  count: number
  /** Changes with every change the user makes to the selection; see settle. */
  version: SelectionVersion
  toggle: (id: string, pageIds: string[]) => void
  togglePage: (pageIds: string[]) => void
  /** Selects the total items the query matches now, which digest names. */
  selectAllMatching: (total: number, digest: string) => void
  /**
   * Applies the outcome of a bulk request sent for the selection at version:
   * keeps the given ids selected, or clears the selection when there are
   * none. Does nothing when the user changed the selection since, so a
   * request that ends late never replaces or clears one the user made in
   * the meantime. The version stays: another request sent for the same
   * selection, or a retry of the ids this one kept, still applies its own
   * outcome after this one.
   */
  settle: (version: SelectionVersion, keep: string[]) => void
  clear: () => void
  /** The selection as a bulk request names it. */
  toRequest: (query: string) => CommoditySelection
}

// useCommoditySelection holds the Items list selection: ids picked one by
// one or a page at a time, or every item the query matches. A new query
// clears it, so a selection never carries over to items the user did not
// pick. A new page (pageKey: the page number and page size) clears ids
// picked on the page; it keeps "all matching", which covers every page.
//
// "All matching" is not a list of ids: it keeps the total and the selection
// digest the list gave when the user chose it, and a bulk request sends the
// query with both (toRequest). The server resolves the query and refuses
// the request when it selects other items by then. Keeping them from that
// moment, rather than from the latest refetch, holds the action to the items
// the user chose, not ones a background refresh swapped in.
//
// Unchecking one row of "all matching" turns the selection into the ids of
// the page's rows minus that one. Every row of the page shows as checked in
// "all matching" (checkedOn), so the result is what the user sees checked,
// whatever a refetch put on the page; the bar's count changes with it, and
// a request for ids needs no digest, since the user sees each item.
//
// With memory, the selection belongs to the list's history entry and
// outlives a visit to another page: it comes back when the user returns to
// the entry, without the items the list no longer holds. An entry that
// replaces the list's own (a new page) takes the selection with it.
export function useCommoditySelection(
  queryKey: string,
  pageKey: string,
  memory?: SelectionMemory
): CommoditySelectionControls {
  const entry = memory?.entry
  const replaced = memory?.replaced ?? false
  const holding = memory?.holding
  const [state, setState] = useState<SelectionState>(() => {
    const place = { queryKey, pageKey, entry }
    return savedSelection(place) ?? next(place, [], null)
  })

  useEffect(() => {
    const place = { queryKey, pageKey, entry }
    // eslint-disable-next-line react-hooks/set-state-in-effect -- a new query or history entry starts a new selection, and ids picked on a page do not outlive it
    setState((s) => {
      // The list stays on screen when a link or Back leads to another entry
      // of it: that entry brings its own selection back, or starts without.
      if (s.entry !== entry && !replaced) return savedSelection(place) ?? next(place, [], null)
      if (s.queryKey !== queryKey) return next(place, [], null)
      if (s.pageKey === pageKey) return s.entry === entry ? s : { ...s, entry }
      return s.matching ? { ...s, pageKey, entry } : next(place, [], null)
    })
  }, [queryKey, pageKey, entry, replaced])

  // A selection brought back drops the items the list no longer holds, as
  // when one was deleted or no longer matches. "All matching" stays only
  // while the query matches the same items.
  const restored = state.restored
  useEffect(() => {
    if (!holding || !restored) return
    // eslint-disable-next-line react-hooks/set-state-in-effect -- the list's items settle what a restored selection keeps
    setState((s) => {
      if (!s.restored) return s
      if (s.matching) {
        const same =
          s.matching.total === holding.total && s.matching.digest === holding.selectionDigest
        return same ? { ...s, restored: false } : next(s, [], null)
      }
      const shown = new Set(holding.commodities.map((c) => c.id))
      return next(
        s,
        [...s.ids].filter((id) => shown.has(id)),
        null
      )
    })
  }, [holding, restored])

  // Until the selection follows a new entry, it is still the last entry's.
  useEffect(() => {
    if (entry !== undefined && state.entry === entry) saveSelection(entry, state)
  }, [entry, state])

  const toggle = useCallback((id: string, pageIds: string[]) => {
    setState((s) => {
      // Unchecking a row of "all matching" leaves the rest of the page.
      const ids = new Set(s.matching ? pageIds : s.ids)
      if (ids.has(id)) ids.delete(id)
      else ids.add(id)
      return changed(s, ids)
    })
  }, [])

  const togglePage = useCallback((pageIds: string[]) => {
    setState((s) => {
      if (s.matching) return next(s, [], null)
      const all = pageIds.length > 0 && pageIds.every((id) => s.ids.has(id))
      const ids = new Set(s.ids)
      for (const id of pageIds) {
        if (all) ids.delete(id)
        else ids.add(id)
      }
      return changed(s, ids)
    })
  }, [])

  const selectAllMatching = useCallback(
    (total: number, digest: string) => setState((s) => next(s, [], { total, digest })),
    []
  )
  const settle = useCallback(
    (version: SelectionVersion, keep: string[]) =>
      setState((s) => (s.version === version ? changed(s, keep, version) : s)),
    []
  )
  const clear = useCallback(() => setState((s) => next(s, [], null)), [])

  return useMemo(
    () => ({
      allMatching: state.matching !== null,
      ids: state.ids,
      checkedOn: (pageIds) => (state.matching ? new Set(pageIds) : state.ids),
      count: state.matching ? state.matching.total : state.ids.size,
      version: state.version,
      toggle,
      togglePage,
      selectAllMatching,
      settle,
      clear,
      toRequest: (query) =>
        state.matching
          ? { query, expectedCount: state.matching.total, expectedDigest: state.matching.digest }
          : { ids: [...state.ids] },
    }),
    [state, toggle, togglePage, selectAllMatching, settle, clear]
  )
}
