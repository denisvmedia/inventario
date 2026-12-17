import { defaultFilter } from "cmdk"

function fold(text: string): string {
  return text.normalize("NFD").replace(/\p{M}/gu, "").toLocaleLowerCase()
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

// The command palette's score for a page. cmdk sorts the rows by score and
// the groups by their best row, and the search results score 1. A page the
// query names scores above them, so the Pages group comes first and Enter
// opens the page (#3294). A looser fuzzy match stays below the results.
// Accents count as their base letter in both.
export function pageMatchScore(label: string, search: string, keywords?: string[]): number {
  const score = defaultFilter(fold(label), fold(search), keywords?.map(fold))
  if (namesPage(label, search)) return 1 + score
  return Math.min(score, 0.99)
}
