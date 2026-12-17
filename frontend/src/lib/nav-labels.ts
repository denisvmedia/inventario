import { useTranslation } from "react-i18next"

import type { NavSectionId } from "@/features/navigation/destinations"

// useNavLabels resolves the visible labels of the sidebar / command-palette
// nav entries, keyed by their full namespace-qualified `labelKey` (e.g.
// "common:nav.items").
//
// We call `t()` with explicit string literals here — one per key — so
// i18next-cli's AST extractor sees real keys and never invents a literal
// "${labelKey}" entry from a variable call. Passing `t` as a parameter
// from the call site or building a template literal both trip the same
// extractor heuristic. preservePatterns alone can't prevent the addition.
//
// Centralised here so AppSidebar and CommandPalette stay in sync.
export function useNavLabels(): Readonly<Record<string, string>> {
  const { t } = useTranslation()
  return {
    "common:nav.inbox": t("common:nav.inbox"),
    "common:nav.locations": t("common:nav.locations"),
    "common:nav.items": t("common:nav.items"),
    "common:nav.upcoming": t("common:nav.upcoming"),
    "common:nav.warranties": t("common:nav.warranties"),
    "common:nav.maintenance": t("common:nav.maintenance"),
    "common:nav.lent": t("common:nav.lent"),
    "common:nav.inService": t("common:nav.inService"),
    "common:nav.tags": t("common:nav.tags"),
    "common:nav.sellers": t("common:nav.sellers"),
    "common:nav.itemTypes": t("common:nav.itemTypes"),
    "common:nav.customFields": t("common:nav.customFields"),
    "common:nav.files": t("common:nav.files"),
    "common:nav.members": t("common:nav.members"),
    "common:nav.backup": t("common:nav.backup"),
    "common:nav.system": t("common:nav.system"),
    "common:nav.profile": t("common:nav.profile"),
    "common:nav.preferences": t("common:nav.preferences"),
    "common:nav.reports": t("common:nav.reports"),
    "common:nav.search": t("common:nav.search"),
    "common:nav.trash": t("common:nav.trash"),
    "common:nav.help": t("common:nav.help"),
  }
}

// The label of one entry; an unknown key comes back as it is.
export function useNavLabel(labelKey: string): string {
  return useNavLabels()[labelKey] ?? labelKey
}

// useNavSectionLabel resolves the heading of a sidebar section, which the
// command palette also shows next to each page. Literal keys, for the same
// reason as above.
export function useNavSectionLabel(section: NavSectionId): string {
  const { t } = useTranslation()
  switch (section) {
    case "inventory":
      return t("common:nav.groupInventory")
    case "followUp":
      return t("common:nav.groupFollowUp")
    case "catalog":
      return t("common:nav.groupCatalog")
    case "group":
      return t("common:nav.groupManage")
    case "personal":
      return t("common:nav.groupPersonal")
  }
}
