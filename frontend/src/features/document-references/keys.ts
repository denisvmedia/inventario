export const documentReferenceKeys = {
  group: (slug: string) => ["document-references", slug] as const,
  items: (slug: string, ids: string[]) => [...documentReferenceKeys.group(slug), ids] as const,
}
