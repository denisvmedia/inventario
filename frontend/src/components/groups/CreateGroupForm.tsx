import { useEffect, useState } from "react"
import { useForm, Controller, useWatch } from "react-hook-form"
import { zodResolver } from "@hookform/resolvers/zod"
import { useTranslation } from "react-i18next"
import { ArrowRight, Home, Library, type LucideIcon } from "lucide-react"

import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group"
import { CurrencyCombobox } from "@/components/CurrencyCombobox"
import { FieldError } from "@/components/FieldError"
import { ServerErrorBanner } from "@/components/ServerErrorBanner"
import { IconPicker } from "@/components/groups/IconPicker"
import { useCreateGroup } from "@/features/group/hooks"
import {
  createGroupSchema,
  GROUP_KINDS,
  type CreateGroupInput,
  type GroupKind,
} from "@/features/group/schemas"
import { useAppToast } from "@/hooks/useAppToast"
import { applyServerFieldErrors, shouldShowGenericError } from "@/lib/form-errors"
import { classifyServerError, type ClassifiedServerError } from "@/lib/server-error"
import type { LocationGroup } from "@/features/group/api"
import { capCodePoints } from "@/lib/text-length"

const KIND_ICONS: Record<GroupKind, LucideIcon> = { household: Home, collection: Library }

interface CreateGroupFormProps {
  mode: "page" | "welcome" | "first-item"
  initialName?: string
  initialCurrency?: string
  onCreated: (group: LocationGroup & { slug: string }) => void
  onCancel?: () => void
}

// All entry points share currency validation, the Collection preset and
// partial-success feedback. The compact first-group flows omit the icon.
export function CreateGroupForm({
  mode,
  initialName = "",
  initialCurrency = "USD",
  onCreated,
  onCancel,
}: CreateGroupFormProps) {
  const { t } = useTranslation()
  const welcome = mode === "welcome"
  const mutation = useCreateGroup()
  const toast = useAppToast()
  const [serverError, setServerError] = useState<ClassifiedServerError | null>(null)

  const form = useForm<CreateGroupInput>({
    resolver: zodResolver(createGroupSchema),
    defaultValues: {
      name: initialName,
      icon: "",
      group_currency: initialCurrency,
      kind: "household",
    },
  })

  const name = useWatch({ control: form.control, name: "name" })

  useEffect(() => {
    const sub = form.watch(() => {
      if (serverError) setServerError(null)
    })
    return () => sub.unsubscribe()
  }, [form, serverError])

  async function onSubmit(values: CreateGroupInput) {
    setServerError(null)
    try {
      const collection = values.kind === "collection"
      const created = await mutation.mutateAsync({
        name: values.name.trim(),
        icon: values.icon || undefined,
        group_currency: values.group_currency.toUpperCase(),
        ...(collection ? { collection_set: true, hidden_sections: ["warranties"] } : {}),
      })
      // The BE invariant is that every persisted group carries a slug
      // (assigned at create-time inside the transaction). A response
      // without one means something is off — surface it as an error
      // and stay on the form rather than silently navigating to
      // /no-group, which would *also* drop the user's active group
      // context when they came from GroupSelector → "Create new
      // group" (the previous fallback). #1886.
      if (!created.slug) {
        // Dedicated key so the user isn't told to "try again" (the group
        // exists; a retry would duplicate it) — they need to reload so
        // RootRedirect can resolve the freshly-created group via the
        // invalidated /groups cache.
        setServerError({ kind: "unknown", message: t("groups:create.errorMissingSlug") })
        return
      }
      if (collection && !created.collectionSet?.added) {
        toast.error(t("groups:create.collectionSetFailed"))
      } else {
        toast.success(t("groups:create.successToast"))
      }
      onCreated({ ...created, slug: created.slug })
    } catch (err) {
      const fieldResult = applyServerFieldErrors(err, form.setError, {
        fields: Object.keys(createGroupSchema.shape),
      })
      setServerError(
        shouldShowGenericError(fieldResult)
          ? classifyServerError(err, t("groups:create.errorGeneric"))
          : null
      )
    }
  }

  return (
    <form
      className={welcome ? "space-y-3" : "space-y-5 rounded-xl border border-border bg-card p-5"}
      onSubmit={form.handleSubmit(onSubmit)}
      noValidate
    >
      <div className="space-y-1.5">
        <Label htmlFor="group-name">{t("groups:create.nameLabel")}</Label>
        <Input
          id="group-name"
          placeholder={t("groups:create.namePlaceholder")}
          autoComplete="off"
          disabled={mutation.isPending}
          aria-invalid={!!form.formState.errors.name}
          aria-describedby={form.formState.errors.name?.message ? "group-name-error" : undefined}
          data-testid={welcome ? "no-group-name-input" : "group-name-input"}
          onInput={(e) => {
            if (welcome) e.currentTarget.value = capCodePoints(e.currentTarget.value, 100)
          }}
          {...form.register("name")}
        />
        <FieldError
          id="group-name-error"
          testId="group-name-error"
          message={form.formState.errors.name?.message}
        />
      </div>

      {mode === "page" && (
        <div className="space-y-1.5">
          <Label>{t("groups:create.iconLabel")}</Label>
          <p className="text-[11px] text-muted-foreground">{t("groups:create.iconHelp")}</p>
          <Controller
            control={form.control}
            name="icon"
            render={({ field }) => (
              <IconPicker
                value={field.value}
                onChange={field.onChange}
                disabled={mutation.isPending}
                testId="group-create-icon-picker"
                invalid={!!form.formState.errors.icon}
                describedBy={form.formState.errors.icon?.message ? "group-icon-error" : undefined}
              />
            )}
          />
          <FieldError
            id="group-icon-error"
            testId="group-icon-error"
            message={form.formState.errors.icon?.message}
          />
        </div>
      )}

      <div className="space-y-1.5">
        <Label htmlFor="group-currency">{t("groups:create.currencyLabel")}</Label>
        <Controller
          control={form.control}
          name="group_currency"
          render={({ field }) => (
            <CurrencyCombobox
              id="group-currency"
              value={field.value}
              onChange={(next) => field.onChange(next)}
              disabled={mutation.isPending}
              ariaInvalid={!!form.formState.errors.group_currency}
              ariaDescribedBy={
                form.formState.errors.group_currency
                  ? "group-currency-error"
                  : "group-currency-help"
              }
              ariaLabel={t("groups:create.currencyLabel")}
            />
          )}
        />
        <p id="group-currency-help" className="text-xs text-muted-foreground">
          {t("groups:create.currencyHelp")}
        </p>
        <FieldError
          id="group-currency-error"
          testId="group-currency-error"
          message={form.formState.errors.group_currency?.message}
        />
      </div>

      <div className="space-y-1.5">
        <Label id="group-kind-label">{t("groups:create.kindLabel")}</Label>
        <Controller
          control={form.control}
          name="kind"
          render={({ field }) => (
            <RadioGroup
              value={field.value}
              onValueChange={field.onChange}
              aria-labelledby="group-kind-label"
              className="grid gap-2 sm:grid-cols-2"
              disabled={mutation.isPending}
              data-testid="group-kind"
            >
              {GROUP_KINDS.map((kind) => {
                const id = `group-kind-${kind}`
                const Icon = KIND_ICONS[kind]
                return (
                  <Label
                    key={kind}
                    htmlFor={id}
                    className="flex cursor-pointer items-start gap-3 rounded-md border border-input px-3 py-2.5 font-normal transition-colors has-[[data-state=checked]]:border-primary has-[[data-state=checked]]:bg-primary/10"
                  >
                    <RadioGroupItem
                      id={id}
                      value={kind}
                      className="mt-0.5"
                      data-testid={`group-kind-${kind}`}
                    />
                    <span className="space-y-0.5">
                      <span className="flex items-center gap-1.5 text-sm font-medium">
                        <Icon className="size-4 text-muted-foreground" aria-hidden="true" />
                        {kindLabel(t, kind)}
                      </span>
                      <span className="block text-xs text-muted-foreground">
                        {kindDescription(t, kind)}
                      </span>
                    </span>
                  </Label>
                )
              })}
            </RadioGroup>
          )}
        />
        <p className="text-[11px] text-muted-foreground">{t("groups:create.kindHelp")}</p>
      </div>

      <ServerErrorBanner
        error={serverError}
        testId={welcome ? "no-group-server-error" : "create-group-server-error"}
      />

      <div className="flex justify-end gap-2 pt-2">
        {onCancel && (
          <Button
            type="button"
            variant="ghost"
            onClick={onCancel}
            disabled={mutation.isPending}
            data-testid="create-group-cancel"
          >
            {t("groups:create.cancel")}
          </Button>
        )}
        <Button
          type="submit"
          className={welcome ? "ml-auto gap-2" : "gap-2"}
          disabled={mutation.isPending || (welcome && !name.trim())}
          data-testid={
            welcome
              ? "no-group-submit"
              : mode === "first-item"
                ? "first-item-create-group"
                : "create-group-submit"
          }
        >
          {mutation.isPending ? t("groups:create.submitting") : t("groups:create.submit")}
          {!mutation.isPending ? <ArrowRight className="size-4" /> : null}
        </Button>
      </div>
    </form>
  )
}

type TFn = ReturnType<typeof useTranslation>["t"]

// Literal keys per kind, so the i18n extractor can check each one.
function kindLabel(t: TFn, kind: GroupKind): string {
  switch (kind) {
    case "household":
      return t("groups:create.kinds.household.label")
    case "collection":
      return t("groups:create.kinds.collection.label")
  }
}

function kindDescription(t: TFn, kind: GroupKind): string {
  switch (kind) {
    case "household":
      return t("groups:create.kinds.household.description")
    case "collection":
      return t("groups:create.kinds.collection.description")
  }
}
