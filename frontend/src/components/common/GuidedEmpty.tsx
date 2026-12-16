import type { ReactNode } from "react"
import type { LucideIcon } from "lucide-react"

// Page-level first use. Shorter filtered and inline states keep their controls.
export function GuidedEmpty({
  icon: Icon,
  title,
  description,
  children,
  testId,
}: {
  icon: LucideIcon
  title: string
  description: string
  children?: ReactNode
  testId?: string
}) {
  return (
    <div
      className="flex flex-1 flex-col items-center justify-center gap-6 px-6 py-12 text-center sm:py-24"
      data-testid={testId}
    >
      <div className="flex size-32 items-center justify-center rounded-full bg-muted/60">
        <div className="flex size-20 items-center justify-center rounded-full bg-muted">
          <Icon className="size-10 text-muted-foreground" aria-hidden="true" />
        </div>
      </div>
      <div className="max-w-sm space-y-2">
        <h2 className="text-lg font-semibold tracking-tight">{title}</h2>
        <p className="text-sm leading-relaxed text-muted-foreground">{description}</p>
      </div>
      {children ? (
        <div className="flex flex-wrap items-center justify-center gap-2">{children}</div>
      ) : null}
    </div>
  )
}
