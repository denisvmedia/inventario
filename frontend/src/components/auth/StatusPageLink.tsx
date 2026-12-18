import { ExternalLink } from "lucide-react"
import { useTranslation } from "react-i18next"

import { useFeatureFlag } from "@/features/feature-flags/hooks"

// "Service status" link under every sign-in screen (#2150). The operator sets
// the address with --status-page-url; the server checks that it is an
// absolute http(s) URL and serves it on the public /feature-flags payload.
// Nothing renders while the flags load, when they fail, or when no address is
// set. The scheme is checked again here so that nothing but an http(s) address
// ever becomes a link on a page anonymous visitors open. The link opens in a
// new tab so the sign-in form stays where it was.
const HTTP_URL = /^https?:\/\//i

export function StatusPageLink() {
  const { t } = useTranslation("auth")
  const url = useFeatureFlag("status_page_url")
  if (!url || !HTTP_URL.test(url)) return null
  return (
    <p className="mt-6 text-center">
      <a
        href={url}
        target="_blank"
        rel="noopener noreferrer"
        className="inline-flex items-center gap-1 text-xs text-muted-foreground transition-colors hover:text-foreground"
        data-testid="auth-status-page-link"
      >
        {t("auth:layout.serviceStatus")}{" "}
        <span className="sr-only">({t("auth:layout.opensInNewTab")})</span>
        <ExternalLink className="size-3" aria-hidden="true" />
      </a>
    </p>
  )
}
