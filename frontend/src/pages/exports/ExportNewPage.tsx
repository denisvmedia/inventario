import { ArrowLeft, ArrowRight } from "lucide-react"
import { type ReactNode, type RefObject, useState } from "react"
import { useTranslation } from "react-i18next"
import { Link, useNavigate, useSearchParams } from "react-router-dom"

import { ScopeDocsLink } from "@/components/exports/ScopeDocsLink"
import { SelectedItemsPicker } from "@/components/exports/SelectedItemsPicker"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { Page, PageHeader } from "@/components/ui/page"
import { Skeleton } from "@/components/ui/skeleton"
import { type ExportSelectedItem, type ExportType } from "@/features/export/api"
import { useCreateExport } from "@/features/export/hooks"
import {
  defaultDescriptionExample,
  includesDraftsAndStandaloneFiles,
  type WizardExportType,
} from "@/features/export/scope"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useAppToast } from "@/hooks/useAppToast"
import { useStepFocus } from "@/hooks/useStepFocus"
import { parseServerError } from "@/lib/server-error"
import { capCodePoints } from "@/lib/text-length"
import { cn } from "@/lib/utils"

type WizardStep = 1 | 2

function parseStep(raw: string | null): WizardStep {
  return raw === "2" ? 2 : 1
}

interface WizardState {
  type: WizardExportType
  description: string
  selected_items: ExportSelectedItem[]
}

const initialState: WizardState = {
  type: "full_database",
  description: "",
  selected_items: [],
}

// Two-step wizard: pick scope (1) → confirm + submit (2). On success
// the user is sent straight to the export detail page — the canonical
// "watch this export" surface (status badge polling, download CTA,
// restore CTA, restore history). Lands the user where they can take the
// next action (Restore) without an extra "Open" click.
export function ExportNewPage() {
  const { t } = useTranslation(["exports", "common"])
  const toast = useAppToast()
  const navigate = useNavigate()
  const [searchParams, setSearchParams] = useSearchParams()
  const { currentGroup } = useCurrentGroup()
  const groupReady = !!currentGroup
  const slug = currentGroup?.slug ?? ""
  const groupName = currentGroup?.name ?? ""

  const [state, setState] = useState<WizardState>(initialState)
  const [scopeError, setScopeError] = useState<string | null>(null)
  const step = parseStep(searchParams.get("step"))
  // Next and Back leave with their step: the focus goes to the step list's
  // entry for the new step, which a screen reader reads as "Step 2 of 2 —
  // Confirm" (#3398).
  const [currentStepRef, requestStepFocus] = useStepFocus<HTMLLIElement, WizardStep>(step)

  const createMutation = useCreateExport()

  function patchStepInUrl(next: WizardStep) {
    requestStepFocus(next)
    setSearchParams(
      (prev) => {
        const params = new URLSearchParams(prev)
        params.set("step", String(next))
        return params
      },
      { replace: true }
    )
  }

  function onScopeNext() {
    if (state.type === "selected_items" && state.selected_items.length === 0) {
      setScopeError(t("exports:validation.selectedItemsRequired"))
      return
    }
    setScopeError(null)
    patchStepInUrl(2)
  }

  function onConfirmSubmit() {
    createMutation.mutate(
      {
        type: state.type as ExportType,
        description: state.description,
        selected_items: state.type === "selected_items" ? state.selected_items : undefined,
      },
      {
        onSuccess: (created) => {
          // Navigate to the detail page — that's the canonical "watch
          // this export" surface (status badge polling, download CTA,
          // restore CTA, restore history).
          navigate(`/g/${encodeURIComponent(slug)}/exports/${encodeURIComponent(created.id)}`)
        },
        onError: (err) => {
          // Surface the JSON:API `errors[].detail` (or `.title`) so the user
          // sees the real reason (e.g. "Description must be 500 chars or
          // fewer") instead of the bare HTTP wrapper. The bare wrapper read
          // as: "Request to /api/v1/g/.../exports failed with 422".
          const message = parseServerError(err, String(err))
          toast.error(t("exports:errors.createFailed", { error: message }))
        },
      }
    )
  }

  if (!groupReady) {
    return (
      <Page width="narrow" className="gap-4" data-testid="page-export-new-loading">
        <RouteTitle title={t("exports:wizard.title")} />
        <Skeleton className="h-8 w-1/2" />
        <Skeleton className="h-32 w-full" />
        <Skeleton className="h-24 w-full" />
      </Page>
    )
  }

  return (
    <Page width="narrow" data-testid="page-export-new">
      <RouteTitle title={t("exports:wizard.title")} />
      <PageHeader
        size="detail"
        title={t("exports:wizard.title")}
        subtitle={t("exports:wizard.intro", { group: groupName })}
        subtitleClassName="max-w-prose text-sm"
        actions={
          <Button asChild variant="ghost" size="sm">
            <Link to={`/g/${encodeURIComponent(slug)}/exports`}>{t("exports:wizard.cancel")}</Link>
          </Button>
        }
      />

      <WizardSteps step={step} currentRef={currentStepRef} />

      {step === 1 && (
        <Step1
          groupName={groupName}
          state={state}
          setState={setState}
          errorMessage={scopeError ?? undefined}
          onNext={onScopeNext}
        />
      )}

      {step === 2 && (
        <Step2
          groupName={groupName}
          state={state}
          setState={setState}
          isPending={createMutation.isPending}
          onBack={() => patchStepInUrl(1)}
          onSubmit={onConfirmSubmit}
        />
      )}
    </Page>
  )
}

// WizardSteps lists the steps. Each entry reads as "Step 1 of 2 — What to
// export"; the number and the title on screen are hidden from screen
// readers, which read that line instead. The current entry is marked
// aria-current="step" and takes the focus on a step change (useStepFocus).
function WizardSteps({
  step,
  currentRef,
}: {
  step: WizardStep
  currentRef: RefObject<HTMLLIElement | null>
}) {
  const { t } = useTranslation(["exports"])
  const items: Array<{ index: WizardStep; titleKey: string }> = [
    { index: 1, titleKey: "exports:wizard.step1Title" },
    { index: 2, titleKey: "exports:wizard.step2Title" },
  ]
  return (
    <ol
      className="flex flex-wrap items-center gap-2 text-sm"
      data-testid="wizard-steps"
      aria-label={t("exports:wizard.stepsLabel")}
    >
      {items.map((item, idx) => {
        const active = item.index === step
        const done = item.index < step
        const title = t(item.titleKey)
        return (
          <li
            key={item.index}
            ref={active ? currentRef : undefined}
            tabIndex={active ? -1 : undefined}
            aria-current={active ? "step" : undefined}
            className="flex items-center gap-2 outline-none"
          >
            <span
              aria-hidden="true"
              className={cn(
                "inline-flex size-6 items-center justify-center rounded-full border text-xs font-semibold",
                active && "border-primary bg-primary text-primary-foreground",
                done && !active && "border-primary/40 bg-primary/10 text-primary",
                !active && !done && "border-muted text-muted-foreground"
              )}
              data-testid={`wizard-step-${item.index}`}
              data-active={active || undefined}
            >
              {item.index}
            </span>
            <span
              aria-hidden="true"
              className={cn("text-sm", active ? "font-medium" : "text-muted-foreground")}
            >
              {title}
            </span>
            <span className="sr-only">
              {t("exports:wizard.stepCounter", {
                current: item.index,
                total: items.length,
                label: title,
              })}
            </span>
            {idx < items.length - 1 && (
              <span aria-hidden="true" className="px-2 text-muted-foreground">
                /
              </span>
            )}
          </li>
        )
      })}
    </ol>
  )
}

interface Step1Props {
  groupName: string
  state: WizardState
  setState: (next: WizardState) => void
  errorMessage?: string
  onNext: () => void
}

function Step1({ groupName, state, setState, errorMessage, onNext }: Step1Props) {
  const { t } = useTranslation(["exports"])
  return (
    <section className="flex flex-col gap-5" data-testid="wizard-step-1-content">
      <fieldset className="flex flex-col gap-3">
        <legend className="mb-2 text-sm font-medium" data-testid="wizard-scope-legend">
          {t("exports:wizard.scopeLegend", { group: groupName })}
        </legend>
        <ScopeRadio
          value={state.type}
          onChange={(type) => setState({ ...state, type })}
          option="full_database"
          titleKey="exports:wizard.scope.fullDatabase"
          hintKey="exports:wizard.scope.fullDatabaseHint"
        />
        <ScopeRadio
          value={state.type}
          onChange={(type) => setState({ ...state, type })}
          option="selected_items"
          titleKey="exports:wizard.scope.selectedItems"
          hintKey="exports:wizard.scope.selectedItemsHint"
        />
      </fieldset>

      {state.type === "selected_items" && (
        <div className="flex flex-col gap-2 rounded-md border bg-muted/20 p-3">
          <p className="text-sm font-medium">{t("exports:wizard.scopePicker.title")}</p>
          <SelectedItemsPicker
            value={state.selected_items}
            onChange={(selected_items) => setState({ ...state, selected_items })}
            errorMessage={errorMessage}
          />
        </div>
      )}

      <BackupContents type={state.type} />

      <div className="flex justify-end gap-2">
        <Button type="button" onClick={onNext} data-testid="wizard-next">
          {t("exports:wizard.next")}
          <ArrowRight className="ml-1.5 size-4" aria-hidden="true" />
        </Button>
      </div>
    </section>
  )
}

// What a backup of the chosen scope holds and leaves out, checked against
// the exporter, with a link to the full list in the user guide.
function BackupContents({ type }: { type: WizardExportType }) {
  const { t } = useTranslation(["exports"])
  const wholeGroup = includesDraftsAndStandaloneFiles(type)
  return (
    <section
      aria-labelledby="wizard-contents-title"
      className="flex flex-col gap-2 rounded-md border bg-muted/20 p-4 text-sm"
      data-testid="wizard-contents"
      data-scope={type}
    >
      <h2 id="wizard-contents-title" className="font-medium">
        {t("exports:contents.title")}
      </h2>
      <p>{wholeGroup ? t("exports:contents.full") : t("exports:contents.selected")}</p>
      <p data-testid="wizard-contents-files">
        {wholeGroup ? t("exports:contents.filesFull") : t("exports:contents.filesSelected")}
      </p>
      <p className="text-muted-foreground" data-testid="wizard-contents-excluded">
        {t("exports:contents.excluded")}
      </p>
      <ScopeDocsLink testId="wizard-contents-link" />
    </section>
  )
}

interface ScopeRadioProps {
  value: WizardState["type"]
  onChange: (next: WizardState["type"]) => void
  option: WizardState["type"]
  titleKey: string
  hintKey: string
}

function ScopeRadio({ value, onChange, option, titleKey, hintKey }: ScopeRadioProps) {
  const { t } = useTranslation(["exports"])
  const checked = value === option
  const id = `wizard-scope-${option}`
  return (
    // eslint-disable-next-line jsx-a11y/label-has-associated-control -- the title <span> below carries the visible text; the rule's traversal misses it because t() returns a string at runtime, not a literal at parse time.
    <label
      htmlFor={id}
      className={cn(
        "flex cursor-pointer items-start gap-3 rounded-md border bg-card px-4 py-3",
        checked && "border-primary/60 bg-primary/5"
      )}
      data-testid={id}
    >
      <input
        id={id}
        type="radio"
        className="mt-1 size-4"
        checked={checked}
        onChange={() => onChange(option)}
        name="wizard-scope"
        value={option}
      />
      <span className="flex flex-col gap-0.5">
        <span className="text-sm font-medium">{t(titleKey)}</span>
        <span className="text-xs text-muted-foreground">{t(hintKey)}</span>
      </span>
    </label>
  )
}

interface Step2Props {
  groupName: string
  state: WizardState
  setState: (next: WizardState) => void
  isPending: boolean
  onBack: () => void
  onSubmit: () => void
}

function Step2({ groupName, state, setState, isPending, onBack, onSubmit }: Step2Props) {
  const { t } = useTranslation(["exports", "common"])
  const example = defaultDescriptionExample(groupName, state.type)
  const wholeGroup = includesDraftsAndStandaloneFiles(state.type)
  return (
    <section className="flex flex-col gap-5" data-testid="wizard-step-2-content">
      <div className="flex flex-col gap-2">
        <Label htmlFor="export-description">{t("exports:wizard.descriptionLabelOptional")}</Label>
        <Input
          id="export-description"
          value={state.description}
          onChange={(e) => setState({ ...state, description: capCodePoints(e.target.value, 500) })}
          placeholder={t("exports:wizard.descriptionPlaceholder", { example })}
          data-testid="wizard-description"
          aria-describedby="export-description-hint"
        />
        <p
          id="export-description-hint"
          className="text-xs text-muted-foreground"
          data-testid="wizard-description-hint"
        >
          {t("exports:wizard.descriptionHint", { example })}
        </p>
      </div>

      <dl
        className="grid gap-4 rounded-md border bg-muted/20 p-4 sm:grid-cols-2"
        data-testid="wizard-summary"
      >
        <SummaryRow label={t("exports:wizard.summary.group")} testId="wizard-summary-group">
          {groupName}
        </SummaryRow>
        <SummaryRow label={t("exports:wizard.summary.type")} testId="wizard-summary-type">
          {state.type === "selected_items"
            ? t("exports:scope.selected_items")
            : t("exports:scope.full_database")}
        </SummaryRow>
        <SummaryRow label={t("exports:wizard.summary.files")} testId="wizard-summary-files">
          {wholeGroup
            ? t("exports:wizard.summary.filesFull")
            : t("exports:wizard.summary.filesSelected")}
        </SummaryRow>
        <SummaryRow label={t("exports:wizard.summary.drafts")} testId="wizard-summary-drafts">
          {wholeGroup
            ? t("exports:wizard.summary.draftsIncluded")
            : t("exports:wizard.summary.draftsExcluded")}
        </SummaryRow>
        <SummaryRow label={t("exports:wizard.summary.excluded")} testId="wizard-summary-excluded">
          {t("exports:wizard.summary.excludedValue")}
        </SummaryRow>
        {state.type === "selected_items" && (
          <div className="sm:col-span-2 flex flex-col gap-1">
            <dt className="text-xs uppercase text-muted-foreground">
              {t("exports:wizard.summary.items")}
            </dt>
            <dd className="text-sm">
              {state.selected_items.length === 0
                ? t("exports:wizard.summary.noDescription")
                : state.selected_items.map((item) => item.name || item.id).join(", ")}
            </dd>
          </div>
        )}
      </dl>

      <ScopeDocsLink testId="wizard-summary-link" />

      <div className="flex justify-between gap-2">
        <Button type="button" variant="outline" onClick={onBack} data-testid="wizard-back">
          <ArrowLeft className="mr-1.5 size-4" aria-hidden="true" />
          {t("exports:wizard.back")}
        </Button>
        <Button type="button" onClick={onSubmit} disabled={isPending} data-testid="wizard-submit">
          {isPending ? t("exports:wizard.creating") : t("exports:wizard.submit")}
        </Button>
      </div>
    </section>
  )
}

function SummaryRow({
  label,
  testId,
  children,
}: {
  label: string
  testId: string
  children: ReactNode
}) {
  return (
    <div className="flex flex-col gap-1" data-testid={testId}>
      <dt className="text-xs uppercase text-muted-foreground">{label}</dt>
      <dd className="text-sm font-medium">{children}</dd>
    </div>
  )
}
