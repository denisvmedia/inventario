import { useForm } from "react-hook-form"
import { zodResolver } from "@hookform/resolvers/zod"
import { useTranslation } from "react-i18next"
import { z } from "zod"

import { FieldError } from "@/components/FieldError"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import type { PriceReview } from "@/features/auth/firstItemHandoff"

const amount = z
  .string()
  .trim()
  .refine((value) => value !== "" && Number.isFinite(Number(value)), {
    message: "commodities:validation.notANumber",
  })
  .refine((value) => Number(value) >= 0, { message: "commodities:validation.priceNegative" })

export interface ReviewedPrices {
  current_price?: string
  converted_original_price?: string
}

export function FirstItemPriceReview({
  review,
  onConfirm,
}: {
  review: PriceReview
  onConfirm: (values: ReviewedPrices) => void
}) {
  const { t } = useTranslation()
  const { current, converted, request, valueCurrency, groupCurrency } = review
  const form = useForm({
    resolver: zodResolver(
      z.object({
        current_price: current ? amount : z.string(),
        converted_original_price: converted ? amount : z.string(),
      })
    ),
    defaultValues: { current_price: "", converted_original_price: "" },
  })

  function priceField(field: keyof ReviewedPrices, label: string) {
    const id = `first-item-${field}`
    const previous = request[field]
    const message = form.formState.errors[field]?.message
    return (
      <div className="space-y-1.5">
        <Label htmlFor={id}>{label}</Label>
        {previous != null && (
          <p id={`${id}-previous`} className="text-xs text-muted-foreground">
            {t("landing:resolver.previousAmount", {
              amount: valueCurrency ? `${previous} ${valueCurrency}` : previous,
            })}
          </p>
        )}
        <Input
          id={id}
          type="number"
          min={0}
          step="any"
          required
          {...form.register(field)}
          aria-invalid={!!message}
          aria-describedby={
            message ? `${id}-error` : previous != null ? `${id}-previous` : undefined
          }
        />
        <FieldError id={`${id}-error`} message={message} />
      </div>
    )
  }

  return (
    <form
      className="space-y-5 rounded-xl border border-border bg-card p-5"
      onSubmit={form.handleSubmit((values) =>
        onConfirm({
          ...(current ? { current_price: values.current_price } : {}),
          ...(converted ? { converted_original_price: values.converted_original_price } : {}),
        })
      )}
      noValidate
    >
      <div className="space-y-1.5">
        <h1 className="text-xl font-semibold tracking-tight break-words">
          {t("landing:resolver.reviewTitle", { name: request.name })}
        </h1>
        <p className="text-sm text-muted-foreground">
          {t("landing:resolver.reviewHelp", { groupCurrency })}
        </p>
        {request.original_price != null && (
          <p className="text-sm">
            {t("commodities:fields.originalPrice")} {request.original_price}{" "}
            {request.original_price_currency}
          </p>
        )}
      </div>
      {converted &&
        priceField(
          "converted_original_price",
          t("commodities:fields.convertedOriginalPrice", { groupCurrency })
        )}
      {current &&
        priceField("current_price", t("commodities:fields.currentPriceForeign", { groupCurrency }))}
      <Button type="submit" className="w-full" disabled={form.formState.isSubmitting}>
        {t("landing:resolver.saveItem")}
      </Button>
    </form>
  )
}
