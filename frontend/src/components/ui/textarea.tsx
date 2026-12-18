import * as React from "react"

import { cn } from "@/lib/utils"

// Below md the text is 16px at least: iOS Safari zooms the page into a
// focused field with smaller text, and Cozy and Compact make 1rem smaller
// (useDensity.tsx).
function Textarea({ className, ...props }: React.ComponentProps<"textarea">) {
  return (
    <textarea
      data-slot="textarea"
      className={cn(
        "flex field-sizing-content min-h-16 w-full rounded-md border border-field-border bg-field read-only:bg-muted read-only:border-dashed disabled:bg-muted disabled:border-solid px-3 py-2 text-[length:max(1rem,16px)] shadow-xs transition-[color,box-shadow] outline-none placeholder:text-muted-foreground focus-visible:border-ring focus-visible:ring-[3px] focus-visible:ring-ring disabled:cursor-not-allowed disabled:opacity-50 aria-invalid:border-destructive aria-invalid:ring-destructive/20 md:text-sm dark:aria-invalid:ring-destructive/40",
        className
      )}
      {...props}
    />
  )
}

export { Textarea }
