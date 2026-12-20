export const groupKeys = {
  all: ["group"] as const,
  list: () => [...groupKeys.all, "list"] as const,
  detail: (groupId: string) => [...groupKeys.all, "detail", groupId] as const,
  members: (groupId: string) => [...groupKeys.all, "members", groupId] as const,
  invites: (groupId: string) => [...groupKeys.all, "invites", groupId] as const,
  collectionSet: (groupId: string) => [...groupKeys.all, "collection-set", groupId] as const,
  aiVision: (groupId: string) => [...groupKeys.all, "ai-vision", groupId] as const,
  deliveredDocumentScan: (groupId: string) =>
    [...groupKeys.all, "delivered-document-scan", groupId] as const,
}
