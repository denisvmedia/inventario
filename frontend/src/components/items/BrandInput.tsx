import { useState, type ComponentProps } from "react"

import { SuggestInput } from "@/components/SuggestInput"
import { Input } from "@/components/ui/input"
import { useCommodityBrands } from "@/features/commodities/hooks"
import { useDebouncedValue } from "@/hooks/useDebouncedValue"

type InputProps = Omit<ComponentProps<typeof Input>, "value" | "onChange">

interface BrandInputProps extends InputProps {
  value: string
  onChange: (value: string) => void
}

// BrandInput is a text input that suggests the brands the group's items
// already carry, most used first, once the user has typed something. It
// mirrors the mock's BrandInput (design-mocks AddItemDialog.tsx): the
// suggestions open under the input and a click puts one into it. They come
// from GET /commodities/brands instead of a fixed list. The arrow keys move
// through them and Enter picks one.
export function BrandInput({ value, onChange, ...inputProps }: BrandInputProps) {
  const [open, setOpen] = useState(false)

  const typed = value.trim()
  const query = useDebouncedValue(typed, 200)
  const { data } = useCommodityBrands(query, { enabled: open && query.length > 0 })
  // The value as typed is not a suggestion of itself.
  const suggestions =
    typed.length > 0
      ? (data ?? [])
          .map((b) => b.brand ?? "")
          .filter((b) => b !== "" && b.toLowerCase() !== typed.toLowerCase())
      : []

  return (
    <SuggestInput
      {...inputProps}
      value={value}
      onChange={onChange}
      suggestions={suggestions}
      onOpenChange={setOpen}
      listTestId="brand-suggestions"
    />
  )
}
