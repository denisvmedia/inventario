import * as React from "react"

import { cn } from "@/lib/utils"

// Below md the text is 16px at least: iOS Safari zooms the page into a
// focused field with smaller text, and Cozy and Compact make 1rem smaller
// (useDensity.tsx).
function Input({ className, type, ...props }: React.ComponentProps<"input">) {
  return (
    <input
      type={type}
      data-slot="input"
      className={cn(
        "h-9 w-full min-w-0 rounded-md border border-field-border bg-field read-only:bg-muted read-only:border-dashed disabled:bg-muted disabled:border-solid px-3 py-1 text-[length:max(1rem,16px)] shadow-xs transition-[color,box-shadow] outline-none selection:bg-primary selection:text-primary-foreground file:inline-flex file:h-7 file:border-0 file:bg-transparent file:text-sm file:font-medium file:text-foreground placeholder:text-muted-foreground disabled:pointer-events-none disabled:cursor-not-allowed disabled:opacity-50 md:text-sm dark:scheme-dark",
        "focus-visible:border-ring focus-visible:ring-[3px] focus-visible:ring-ring",
        "aria-invalid:border-destructive aria-invalid:ring-destructive/20 dark:aria-invalid:ring-destructive/40",
        className
      )}
      {...props}
    />
  )
}

export { Input }
