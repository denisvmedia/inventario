import { act, renderHook } from "@testing-library/react"
import { describe, expect, it } from "vitest"

import { useCommoditySelection } from "@/features/commodities/selection"

function setup() {
  return renderHook(({ queryKey, pageKey }) => useCommoditySelection(queryKey, pageKey), {
    initialProps: { queryKey: "q1", pageKey: "1:25" },
  })
}

describe("useCommoditySelection", () => {
  it("unchecking a row of all matching keeps the rows shown as checked, after a refetch too", () => {
    const { result } = setup()
    act(() => result.current.selectAllMatching(30, "digest-30"))

    // A refetch replaced B with C on the page. In all matching mode every
    // row on the page shows as checked, C included.
    const pageIds = ["a", "c"]
    expect([...result.current.checkedOn(pageIds)]).toEqual(["a", "c"])

    act(() => result.current.toggle("a", pageIds))

    // What stays selected is what the user still sees checked, as ids, and
    // the count in the bar follows.
    expect(result.current.allMatching).toBe(false)
    expect([...result.current.checkedOn(pageIds)]).toEqual(["c"])
    expect(result.current.count).toBe(1)
    expect(result.current.toRequest("tags=x")).toEqual({ ids: ["c"] })
  })

  it("keeps the total and digest from the moment of Select all", () => {
    const { result } = setup()
    act(() => result.current.selectAllMatching(30, "digest-30"))
    expect(result.current.toRequest("tags=x")).toEqual({
      query: "tags=x",
      expectedCount: 30,
      expectedDigest: "digest-30",
    })
  })

  it("settles the selection a request was sent for", () => {
    const { result } = setup()
    act(() => result.current.togglePage(["a", "b", "c"]))
    const version = result.current.version

    act(() => result.current.settle(version, ["b"]))
    expect([...result.current.ids]).toEqual(["b"])

    act(() => result.current.togglePage(["a", "b", "c"]))
    act(() => result.current.settle(result.current.version, []))
    expect(result.current.count).toBe(0)
  })

  it("lets every request sent for one selection settle it, in the order they end", () => {
    const { result } = setup()
    act(() => result.current.togglePage(["a", "b"]))
    const version = result.current.version

    // A move and a delete were both sent for a and b. The move ends first
    // and keeps b, which it failed to move; the delete then removes both.
    act(() => result.current.settle(version, ["b"]))
    expect(result.current.version).toBe(version)
    act(() => result.current.settle(version, []))
    expect(result.current.count).toBe(0)
  })

  it("leaves a selection made after the request was sent", () => {
    const { result } = setup()
    act(() => result.current.togglePage(["a", "b"]))
    const version = result.current.version

    act(() => result.current.toggle("z", ["z"]))
    act(() => result.current.settle(version, ["a"]))
    expect([...result.current.ids].sort()).toEqual(["a", "b", "z"])

    act(() => result.current.settle(version, []))
    expect(result.current.count).toBe(3)
  })

  it("leaves the selection of a new query", () => {
    const { result, rerender } = setup()
    act(() => result.current.togglePage(["a", "b"]))
    const version = result.current.version

    rerender({ queryKey: "q2", pageKey: "1:25" })
    act(() => result.current.toggle("n", ["n"]))
    act(() => result.current.settle(version, ["a"]))
    expect([...result.current.ids]).toEqual(["n"])
  })
})

// The list's history entry keeps its selection while the user is on another
// page; Back to the entry mounts the list again with it (#3329).
describe("useCommoditySelection with memory", () => {
  interface Props {
    queryKey: string
    pageKey: string
    entry: string
    replaced?: boolean
    holding?: { commodities: { id?: string }[]; total: number; selectionDigest: string }
  }

  function mount(props: Props) {
    return renderHook(
      ({ queryKey, pageKey, ...memory }: Props) => useCommoditySelection(queryKey, pageKey, memory),
      { initialProps: props }
    )
  }

  function holding(ids: string[], total = ids.length, selectionDigest = "digest") {
    return { commodities: ids.map((id) => ({ id })), total, selectionDigest }
  }

  const list = { queryKey: "q1", pageKey: "1/25", entry: "entry-1" }

  it("comes back on a return to the same entry, query and page", () => {
    const first = mount(list)
    act(() => first.result.current.togglePage(["a", "b"]))
    first.unmount()

    const back = mount(list)
    expect([...back.result.current.ids]).toEqual(["a", "b"])
    expect(back.result.current.count).toBe(2)
  })

  it("starts empty in another entry, for another query or page, and after a clear", () => {
    const first = mount(list)
    act(() => first.result.current.togglePage(["a", "b"]))
    first.unmount()

    for (const other of [
      { ...list, entry: "entry-2" },
      { ...list, queryKey: "q2" },
      { ...list, pageKey: "2/25" },
    ]) {
      const elsewhere = mount(other)
      expect(elsewhere.result.current.count).toBe(0)
      elsewhere.unmount()
    }

    const back = mount(list)
    act(() => back.result.current.clear())
    back.unmount()
    expect(mount(list).result.current.count).toBe(0)
  })

  it("follows the entry when the list replaces it", () => {
    const view = mount(list)
    act(() => view.result.current.selectAllMatching(30, "digest-30"))
    // A page change keeps "all matching"; the router gives the entry a new key.
    view.rerender({ ...list, pageKey: "2/25", entry: "entry-1b", replaced: true })
    expect(view.result.current.count).toBe(30)
    view.unmount()

    const back = mount({ ...list, pageKey: "2/25", entry: "entry-1b" })
    expect(back.result.current.allMatching).toBe(true)
    expect(back.result.current.count).toBe(30)
  })

  it("keeps each entry's selection while the list stays on screen", () => {
    const view = mount(list)
    act(() => view.result.current.togglePage(["a", "b"]))
    // A link to the same list, the Items link in the sidebar.
    view.rerender({ ...list, entry: "entry-2" })
    expect(view.result.current.count).toBe(0)
    act(() => view.result.current.toggle("c", ["c"]))
    // Back, then Forward.
    view.rerender({ ...list, entry: "entry-1" })
    expect([...view.result.current.ids]).toEqual(["a", "b"])
    view.rerender({ ...list, entry: "entry-2" })
    expect([...view.result.current.ids]).toEqual(["c"])
  })

  it("checks the items picked before the list loads too", () => {
    function leaveWith(ids: string[]) {
      const view = mount(list)
      act(() => view.result.current.clear())
      act(() => view.result.current.togglePage(ids))
      view.unmount()
    }

    // The rows the list showed before still take clicks while it loads.
    leaveWith(["a", "b", "c"])
    const toggled = mount(list)
    act(() => toggled.result.current.toggle("a", ["a", "b", "c"]))
    toggled.rerender({ ...list, holding: holding(["a", "c"]) })
    expect([...toggled.result.current.ids]).toEqual(["c"])
    toggled.unmount()

    leaveWith(["a", "b"])
    const paged = mount(list)
    act(() => paged.result.current.togglePage(["x", "y"]))
    paged.rerender({ ...list, holding: holding(["a", "x", "y"]) })
    expect([...paged.result.current.ids].sort()).toEqual(["a", "x", "y"])
    paged.unmount()

    // A bulk request that keeps some of the items selected.
    leaveWith(["a", "b"])
    const settled = mount(list)
    const version = settled.result.current.version
    act(() => settled.result.current.settle(version, ["a", "b"]))
    settled.rerender({ ...list, holding: holding(["a"]) })
    expect([...settled.result.current.ids]).toEqual(["a"])
  })

  it("drops the items the list no longer holds once it loads", () => {
    const first = mount(list)
    act(() => first.result.current.togglePage(["a", "b", "c"]))
    first.unmount()

    const back = mount(list)
    expect(back.result.current.count).toBe(3)
    // b was deleted on its page, c no longer matches.
    back.rerender({ ...list, holding: holding(["a", "d"]) })
    expect([...back.result.current.ids]).toEqual(["a"])
    // Only once: what the user picks next is left alone.
    act(() => back.result.current.toggle("e", ["a", "d", "e"]))
    back.rerender({ ...list, holding: holding(["a", "d"]) })
    expect([...back.result.current.ids].sort()).toEqual(["a", "e"])
  })

  it("keeps all matching only while the query matches the same items", () => {
    const first = mount(list)
    act(() => first.result.current.selectAllMatching(3, "digest-3"))
    first.unmount()

    const same = mount(list)
    same.rerender({ ...list, holding: holding(["a", "b", "c"], 3, "digest-3") })
    expect(same.result.current.allMatching).toBe(true)
    expect(same.result.current.toRequest("q")).toEqual({
      query: "q",
      expectedCount: 3,
      expectedDigest: "digest-3",
    })
    same.unmount()

    const changed = mount(list)
    changed.rerender({ ...list, holding: holding(["a", "b"], 2, "digest-2") })
    expect(changed.result.current.allMatching).toBe(false)
    expect(changed.result.current.count).toBe(0)
  })

  it("still starts a new selection for a new query", () => {
    const first = mount(list)
    act(() => first.result.current.togglePage(["a"]))
    first.unmount()

    const back = mount(list)
    back.rerender({ ...list, queryKey: "q2" })
    expect(back.result.current.count).toBe(0)
  })
})
