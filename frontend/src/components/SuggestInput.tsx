import { useEffect, useId, useRef, useState, type ComponentProps, type KeyboardEvent } from "react"

import { Input } from "@/components/ui/input"
import { cn } from "@/lib/utils"

type InputProps = Omit<ComponentProps<typeof Input>, "value" | "onChange">

export interface SuggestInputProps extends InputProps {
  value: string
  onChange: (value: string) => void
  // suggestions is the list to show under the input, already filtered.
  suggestions: string[]
  // onOpenChange tells the caller when the input wants suggestions, for
  // example to start fetching them only then.
  onOpenChange?: (open: boolean) => void
  listTestId?: string
}

// SuggestInput is a free-text input with a list of suggestions under it. A
// click or Enter on a suggestion puts it into the input; the arrow keys move
// through the list. It replaces <datalist>, which some browsers hide behind
// their own password and address suggestions.
//
// It also asks browsers and password managers not to fill the input, since
// it never holds a login.
export function SuggestInput({
  value,
  onChange,
  suggestions,
  onOpenChange,
  listTestId,
  className,
  onBlur,
  onFocus,
  disabled,
  ...inputProps
}: SuggestInputProps) {
  const [open, setOpenState] = useState(false)
  const [active, setActive] = useState(-1)
  const inputRef = useRef<HTMLInputElement>(null)
  const listRef = useRef<HTMLDivElement>(null)
  const listId = useId()
  const closeTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)

  const showList = open && !disabled && suggestions.length > 0

  useEffect(() => () => clearTimeout(closeTimer.current), [])

  function setOpen(next: boolean) {
    setOpenState(next)
    onOpenChange?.(next)
  }

  useEffect(() => {
    if (active < 0) return
    const el = listRef.current?.children[active] as HTMLElement | undefined
    el?.scrollIntoView?.({ block: "nearest" })
  }, [active])

  function pick(suggestion: string) {
    if (disabled) return
    onChange(suggestion)
    setOpen(false)
    setActive(-1)
  }

  function onKeyDown(e: KeyboardEvent<HTMLInputElement>) {
    if (e.key === "Escape" && showList) {
      e.preventDefault()
      setOpen(false)
      setActive(-1)
      return
    }
    if (!showList) {
      if (e.key === "ArrowDown" && suggestions.length > 0) {
        e.preventDefault()
        setOpen(true)
        setActive(0)
      }
      return
    }
    if (e.key === "ArrowDown") {
      e.preventDefault()
      setActive((i) => (i + 1) % suggestions.length)
    } else if (e.key === "ArrowUp") {
      e.preventDefault()
      setActive((i) => (i <= 0 ? suggestions.length - 1 : i - 1))
    } else if (e.key === "Enter" && active >= 0 && active < suggestions.length) {
      // Picking a suggestion must not submit the form around the input.
      e.preventDefault()
      pick(suggestions[active])
    }
  }

  return (
    <div className="relative w-full">
      <Input
        ref={inputRef}
        {...inputProps}
        value={value}
        disabled={disabled}
        autoComplete="off"
        spellCheck={false}
        data-1p-ignore=""
        data-lpignore="true"
        data-bwignore=""
        data-form-type="other"
        role="combobox"
        aria-autocomplete="list"
        aria-expanded={showList}
        aria-controls={showList ? listId : undefined}
        aria-activedescendant={showList && active >= 0 ? `${listId}-${active}` : undefined}
        className={className}
        onChange={(e) => {
          onChange(e.target.value)
          setOpen(true)
          setActive(-1)
        }}
        onFocus={(e) => {
          // A blur just before must not close the list opened again here.
          clearTimeout(closeTimer.current)
          setOpen(true)
          onFocus?.(e)
        }}
        onBlur={(e) => {
          // Closing later lets a click on a suggestion land first.
          closeTimer.current = setTimeout(() => setOpen(false), 150)
          onBlur?.(e)
        }}
        onKeyDown={onKeyDown}
      />
      {showList ? (
        <div
          ref={listRef}
          id={listId}
          role="listbox"
          className="absolute top-full z-50 mt-1 max-h-64 w-full overflow-y-auto rounded-lg border border-border bg-popover"
          data-testid={listTestId}
        >
          {suggestions.map((suggestion, i) => (
            <button
              key={suggestion}
              id={`${listId}-${i}`}
              type="button"
              role="option"
              aria-selected={i === active}
              tabIndex={-1}
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => {
                pick(suggestion)
                inputRef.current?.blur()
              }}
              className={cn(
                "w-full px-3 py-2 text-left text-sm transition-colors hover:bg-accent hover:text-accent-foreground",
                i === active && "bg-accent text-accent-foreground"
              )}
            >
              {suggestion}
            </button>
          ))}
        </div>
      ) : null}
    </div>
  )
}
