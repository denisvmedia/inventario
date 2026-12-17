import type { RefObject } from "react"
import type { pdfjsLib } from "@/lib/pdfjs"

type PdfDetails = Pick<pdfjsLib.PDFDocumentProxy, "getMetadata" | "numPages">
export type PdfPromiseRef = RefObject<Promise<PdfDetails> | null>

// A local inspection budget, independent of the server's upload limit.
export const METADATA_LIMIT_MIB = 16
export const METADATA_LIMIT = METADATA_LIMIT_MIB * 1024 * 1024

export type EmbeddedPhoto = {
  kind: "photo"
  width: number
  height: number
  orientation?: number
  make?: string
  model?: string
  captured?: string
  gps?: string
}

export type EmbeddedPdf = {
  kind: "pdf"
  pages: number
  title?: string
  author?: string
  created?: string
  modified?: string
}

export type Inspection = EmbeddedPhoto | EmbeddedPdf | "unsupported" | "large" | "unreadable"

// Keep source text, including incomplete dates and unknown time zones.
// Reject unreasonable field sizes before handing text to the renderer.
export function sourceText(value: unknown): string | undefined {
  if (Array.isArray(value)) {
    if (value.length > 100) throw new Error("Too many metadata values")
    value = value.filter((v): v is string => typeof v === "string").join(", ")
  }
  if (typeof value !== "string" || !value.trim()) return undefined
  if (value.length > 4096) throw new Error("Oversized metadata field")
  return value
}

export async function inspectPdf(pdf: PdfDetails): Promise<EmbeddedPdf> {
  const { info, metadata } = await pdf.getMetadata()
  const fields = info as Record<string, unknown>
  // PDF.js can return null for an absent XMP packet despite its declarations.
  function field(name: string, xmp: string) {
    return sourceText(fields[name]) ?? sourceText(metadata?.get(xmp))
  }
  return {
    kind: "pdf",
    pages: pdf.numPages,
    title: field("Title", "dc:title"),
    author: field("Author", "dc:creator"),
    created: field("CreationDate", "xmp:createdate"),
    modified: field("ModDate", "xmp:modifydate"),
  }
}
