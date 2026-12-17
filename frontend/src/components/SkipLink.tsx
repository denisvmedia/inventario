import { useTranslation } from "react-i18next"

import { Button } from "@/components/ui/button"
import { focusMainContent, MAIN_CONTENT_ID } from "@/components/ui/focus-recovery"

// SkipLink is the first Tab stop of a shell. It takes the focus past the
// sidebar, the top bar and the banners to the start of the page (WCAG 2.4.1,
// Bypass Blocks). It sits above the top edge of the screen and shows in the
// top left corner, as a small button, only while it has the focus.
//
// The click is handled here rather than by the browser: following the hash
// would put it in the URL and leave the focus on the link, since the main
// region takes the focus only when focusMainContent lets it.
export function SkipLink() {
  const { t } = useTranslation()
  return (
    <Button
      asChild
      size="sm"
      className="fixed top-0 left-2 z-50 -translate-y-full transition-none focus:translate-y-2"
    >
      <a
        href={`#${MAIN_CONTENT_ID}`}
        data-testid="skip-link"
        onClick={(event) => {
          event.preventDefault()
          focusMainContent()
        }}
      >
        {t("common:shell.skipToContent")}
      </a>
    </Button>
  )
}
