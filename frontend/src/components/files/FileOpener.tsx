import type { ReactNode } from "react"
import { Link } from "react-router-dom"

// The part of a file card or row that opens the file. On a page that opens
// files at their own address (the Files list) it is a link, with the hand
// cursor, middle-click and open in a new tab. Where a file opens in a panel
// over the page without changing the address, it is a button.
export function FileOpener({
  href,
  onOpen,
  className,
  testId,
  children,
}: {
  href?: string
  onOpen?: () => void
  className: string
  testId?: string
  children: ReactNode
}) {
  if (href !== undefined) {
    return (
      <Link to={href} className={className} data-testid={testId}>
        {children}
      </Link>
    )
  }
  return (
    <button type="button" onClick={onOpen} className={className} data-testid={testId}>
      {children}
    </button>
  )
}
