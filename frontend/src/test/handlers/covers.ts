// The follow-up lists (loans, services, maintenance, upcoming, inbox) send
// an item's cover photo only when the request asks for include=covers, as
// the server does. The fakes follow that, so a page that forgets to ask
// shows no photos in its tests.

export function asksForCovers(params: URLSearchParams): boolean {
  return (params.get("include") ?? "").split(",").some((token) => token.trim() === "covers")
}

// rowsWithCovers returns rows as the server would: with the cover of each
// row's item when the request asks for covers, without it otherwise.
export function rowsWithCovers<T extends { commodity?: object | null }>(
  params: URLSearchParams,
  rows: readonly T[]
): T[] {
  if (asksForCovers(params)) return [...rows]
  return rows.map((row) => {
    if (!row.commodity || !("cover" in row.commodity)) return row
    const commodity: Record<string, unknown> = { ...row.commodity }
    delete commodity.cover
    return { ...row, commodity } as T
  })
}

// entriesWithCovers does the same for inbox entries, which carry the cover
// on the entry itself.
export function entriesWithCovers<T extends { cover?: unknown }>(
  params: URLSearchParams,
  entries: readonly T[]
): T[] {
  if (asksForCovers(params)) return [...entries]
  return entries.map((entry) => {
    if (!("cover" in entry)) return entry
    const copy = { ...entry }
    delete copy.cover
    return copy
  })
}
