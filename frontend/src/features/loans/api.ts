// Pure data-layer functions for the commodity-loans feature slice.
// Hooks live in `./hooks.ts`. Backed by the `/loans` + `/commodities/{id}/loans`
// endpoints introduced under #1452. The dedicated /lent page consumes
// the group-wide list shape; the per-commodity Lend tab consumes the
// per-commodity list.
import { normalizeItemRef, type ItemRef, type ItemRefPayload } from "@/features/commodities/api"
import { http } from "@/lib/http"
import type { Schema } from "@/types"

export type LoanEntity = Schema<"models.CommodityLoan">
export type LoanState = "all" | "open" | "overdue" | "returned"

// LoanCommodityRef mirrors the BE's tiny denormalised view returned
// alongside loans on the group-wide endpoint so the FE can render
// "name → borrower" without a second round-trip, with the item's photo
// (or its type's icon) on the cards.
export type LoanCommodityRef = ItemRef

export interface ListedLoan {
  loan: LoanEntity & { id: string }
  commodity?: LoanCommodityRef
}

// Single-loan response envelope mirrors the project-wide JSON:API
// shape (`{data: {id, type, attributes}}`) — same as commodities,
// areas, files, etc. The pre-#1510 flat shape was a bug on the BE
// side; corrected together with the corresponding `data` wrapping.
interface LoanDetailEnvelope {
  data?: {
    id?: string
    type?: string
    attributes?: LoanEntity
  }
}

// Per-commodity envelope: the BE flattens the loan onto the row and
// omits the commodity ref (it's implied by the URL path). Mirrors the
// shape returned by GET /commodities/{id}/loans.
interface PerCommodityListEnvelope {
  data?: Array<LoanEntity & { id: string }>
  meta?: { loans?: number; total?: number }
}

// Group-wide envelope: each row carries an optional `commodity` ref.
interface GroupListEnvelope {
  data?: Array<LoanEntity & { id: string; commodity?: ItemRefPayload }>
  meta?: { loans?: number; total?: number }
}

interface LoanCountsEnvelope {
  data?: Record<string, number>
}

export interface ListLoansForCommodityResult {
  loans: Array<LoanEntity & { id: string }>
  total: number
}

export async function listLoansForCommodity(
  commodityID: string,
  signal?: AbortSignal
): Promise<ListLoansForCommodityResult> {
  const body = await http.get<PerCommodityListEnvelope>(
    `/commodities/${encodeURIComponent(commodityID)}/loans`,
    { signal }
  )
  return {
    loans: body.data ?? [],
    total: body.meta?.total ?? body.data?.length ?? 0,
  }
}

export interface ListGroupLoansOptions {
  page?: number
  perPage?: number
  state?: LoanState
  // Asks for each item's cover photo (include=covers). The list pages set
  // it; the sidebar counts leave it off so they read no photos.
  covers?: boolean
  signal?: AbortSignal
}

export async function listGroupLoans(
  opts: ListGroupLoansOptions = {}
): Promise<{ loans: ListedLoan[]; total: number }> {
  const params = new URLSearchParams()
  if (opts.page !== undefined) params.set("page", String(opts.page))
  if (opts.perPage !== undefined) params.set("per_page", String(opts.perPage))
  if (opts.state) params.set("state", opts.state)
  if (opts.covers) params.set("include", "covers")
  const qs = params.toString()
  const path = qs ? `/loans?${qs}` : "/loans"
  const body = await http.get<GroupListEnvelope>(path, { signal: opts.signal })
  return {
    loans: (body.data ?? []).map((row) => {
      const { commodity, ...rest } = row
      return {
        loan: rest,
        commodity: normalizeItemRef(commodity),
      }
    }),
    total: body.meta?.total ?? body.data?.length ?? 0,
  }
}

export async function getLoanCounts(
  commodityIDs: string[],
  signal?: AbortSignal
): Promise<Record<string, number>> {
  if (commodityIDs.length === 0) return {}
  const params = new URLSearchParams()
  for (const id of commodityIDs) params.append("commodity_id", id)
  const body = await http.get<LoanCountsEnvelope>(`/loans/counts?${params.toString()}`, { signal })
  return body.data ?? {}
}

export interface StartLoanRequest {
  commodity_id: string
  borrower_name: string
  borrower_contact?: string
  borrower_note?: string
  lent_at: string // YYYY-MM-DD
  due_back_at?: string | null
}

export async function startLoan(req: StartLoanRequest): Promise<LoanEntity & { id: string }> {
  const { commodity_id, ...attrs } = req
  const body = await http.post<LoanDetailEnvelope>(
    `/commodities/${encodeURIComponent(commodity_id)}/loans`,
    {
      data: { type: "commodity_loans", attributes: attrs },
    }
  )
  if (!body.data?.attributes) {
    throw new Error(`Malformed POST /loans response: missing data.attributes`)
  }
  return { ...body.data.attributes, id: body.data.id ?? "" }
}

export interface UpdateLoanRequest {
  borrower_name?: string
  borrower_contact?: string
  borrower_note?: string
  // due_back_at is the one tri-state field on this PATCH (issue
  // #1513). `undefined` (or the key absent) leaves the column
  // untouched; a YYYY-MM-DD string sets it; explicit `null` clears
  // it (open-ended loan). JSON.stringify preserves null and drops
  // undefined keys, so the wire format matches the BE's
  // presence-aware decoder without extra plumbing here.
  due_back_at?: string | null
}

export async function updateLoan(
  commodityID: string,
  loanID: string,
  req: UpdateLoanRequest
): Promise<LoanEntity & { id: string }> {
  const body = await http.patch<LoanDetailEnvelope>(
    `/commodities/${encodeURIComponent(commodityID)}/loans/${encodeURIComponent(loanID)}`,
    {
      data: { id: loanID, type: "commodity_loans", attributes: req },
    }
  )
  if (!body.data?.attributes) {
    throw new Error(`Malformed PATCH /loans/${loanID} response: missing data.attributes`)
  }
  return { ...body.data.attributes, id: body.data.id ?? loanID }
}

// returnedAt defaults to today (server-side) — pass undefined for the
// canonical case. Override by passing a YYYY-MM-DD string for late
// "user marks return on the day-of, after midnight rolled over" cases.
export async function returnLoan(
  commodityID: string,
  loanID: string,
  returnedAt?: string
): Promise<LoanEntity & { id: string }> {
  const payload = returnedAt
    ? {
        data: {
          type: "commodity_loans",
          attributes: { returned_at: returnedAt },
        },
      }
    : undefined
  const body = await http.post<LoanDetailEnvelope>(
    `/commodities/${encodeURIComponent(commodityID)}/loans/${encodeURIComponent(loanID)}/return`,
    payload
  )
  if (!body.data?.attributes) {
    throw new Error(`Malformed POST /loans/${loanID}/return response: missing data.attributes`)
  }
  return { ...body.data.attributes, id: body.data.id ?? loanID }
}

export async function deleteLoan(commodityID: string, loanID: string): Promise<void> {
  await http.del<void>(
    `/commodities/${encodeURIComponent(commodityID)}/loans/${encodeURIComponent(loanID)}`
  )
}

// isOpen / daysOverdue are display helpers. They mirror models.CommodityLoan
// methods on the BE so the FE renders the same overdue badge as the
// /loans list state filter — single source of truth for "what's open."
export function isOpen(loan: Pick<LoanEntity, "returned_at">): boolean {
  return !loan.returned_at
}

export function daysOverdue(
  loan: Pick<LoanEntity, "due_back_at" | "returned_at">,
  now: Date = new Date()
): number {
  if (!isOpen(loan) || !loan.due_back_at) return 0
  const due = new Date(`${loan.due_back_at}T00:00:00Z`)
  if (Number.isNaN(due.getTime())) return 0
  const diff = now.getTime() - due.getTime()
  if (diff <= 0) return 0
  return Math.floor(diff / (1000 * 60 * 60 * 24))
}
