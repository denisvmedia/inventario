import { defaultFilter } from "cmdk"

function fold(text: string): string {
  // toLowerCase, not toLocaleLowerCase: under a Turkish locale "I" would
  // fold to a dotless "ı" and "inbox" would stop naming Inbox.
  return text.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase()
}

// Whether the query is the start of the label or of one of its words, with
// case and accents ignored: "lent", "out" and "lent out" all name Lent out,
// "zaruky" names Záruky.
export function namesPage(label: string, query: string): boolean {
  const q = fold(query.trim())
  if (!q) return false
  const l = fold(label)
  return l.startsWith(q) || l.split(/[\s&/,-]+/).some((word) => word.startsWith(q))
}

// The command palette's score for a page. cmdk sorts the rows inside a
// group by score: a page the query names scores above 1 and comes before
// a looser fuzzy match, which stays below 1. cmdk never reorders the
// groups, so the palette itself moves the Pages group above the records
// when namesPage matches (#3294). Accents count as their base letter in
// both.
export function pageMatchScore(label: string, search: string, keywords?: string[]): number {
  const score = defaultFilter(fold(label), fold(search), keywords?.map(fold))
  if (namesPage(label, search)) return 1 + score
  return Math.min(score, 0.99)
}
