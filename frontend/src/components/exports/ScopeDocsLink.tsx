import { ExternalLink } from "lucide-react"
import { useTranslation } from "react-i18next"

import { BACKUP_SCOPE_DOCS } from "@/features/export/scope"
import { docsPageUrl } from "@/lib/docs-url"

// Link to the section of the user guide that lists what a backup of each
// scope holds and leaves out. Opens the docs written for the running build
// in a new tab.
export function ScopeDocsLink({ testId }: { testId: string }) {
  const { t } = useTranslation(["exports"])
  return (
    <a
      href={docsPageUrl(BACKUP_SCOPE_DOCS.page, BACKUP_SCOPE_DOCS.anchor)}
      target="_blank"
      rel="noreferrer noopener"
      className="inline-flex items-center gap-1 self-start text-sm text-primary underline-offset-4 hover:underline"
      data-testid={testId}
    >
      {t("exports:contents.link")}
      <ExternalLink className="size-3.5" aria-hidden="true" />
      <span className="sr-only">({t("exports:contents.newTab")})</span>
    </a>
  )
}
