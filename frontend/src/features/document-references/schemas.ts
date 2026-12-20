import { z } from "zod"

export function documentAddress(value: string): URL | undefined {
  if (!/^https?:\/\//i.test(value)) return
  try {
    const url = new URL(value)
    if (url.hostname && !url.username && !url.password) return url
  } catch {
    // The form shows its localized URL validation error.
  }
}

const title = z
  .string()
  .trim()
  .refine(
    (value) => Array.from(value).length <= 255,
    "files:linkedDocuments.validation.titleLength"
  )

export const linkDocumentSchema = z.object({
  url: z
    .string()
    .trim()
    .refine(
      (value) => Array.from(value).length <= 2048 && !!documentAddress(value),
      "files:linkedDocuments.validation.url"
    ),
  title,
})

export const renameDocumentSchema = linkDocumentSchema.extend({
  url: z.string(),
  title: title.refine(Boolean, "files:linkedDocuments.validation.titleRequired"),
})

export type LinkDocumentInput = z.infer<typeof linkDocumentSchema>
