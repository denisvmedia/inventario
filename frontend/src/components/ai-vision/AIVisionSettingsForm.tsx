import { useState, type ReactNode } from "react"
import { ArrowDown, ArrowUp, CircleCheck, Plus, Trash2, TriangleAlert } from "lucide-react"
import { useTranslation } from "react-i18next"
import { toast } from "sonner"

import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Badge } from "@/components/ui/badge"
import { SuggestInput } from "@/components/SuggestInput"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group"
import { Switch } from "@/components/ui/switch"
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import {
  TENANT_AI_EFFORT_LEVELS,
  TENANT_AI_PROVIDER_KINDS,
  type TenantAIModelsResult,
  type TenantAIProvider,
  type TenantAIProviderInput,
  type TenantAIProviderTestResult,
  type TenantAIVisionMode,
} from "@/features/admin/api"
import { getServerErrorCode, getServerErrorMeta } from "@/lib/server-error"

// The most providers a tenant or group may list; the server refuses more.
const MAX_PROVIDERS = 5

const DEFAULT_MODEL: Record<string, string> = {
  anthropic: "claude-sonnet-5-5",
  openai: "gpt-4o",
}

// A provider row as the form holds it. `key` is the React key; `id` is the
// stored id (empty for a new row). `apiKey` is what the admin typed: empty
// keeps the stored key, which the server reuses only for the stored kind
// and endpoint (`storedKind`, `storedBaseUrl`). `rev` counts the row's
// edits, so a test result of an older revision is never shown.
interface Row {
  key: string
  id: string
  kind: string
  model: string
  baseUrl: string
  effort: string
  apiKey: string
  apiKeySet: boolean
  apiKeyHint: string
  storedKind: string
  storedBaseUrl: string
  rev: number
}

// A model list and the provider input it was asked with.
type ModelList = {
  gen: number
  identity: string
  ids: string[]
  loading?: boolean
  error?: string
}

// modelGen numbers the model list requests; an answer whose number is no
// longer the row's is dropped.
let modelGen = 0

// providerIdentity is what decides which models a provider offers.
function providerIdentity(row: Row): string {
  return [row.id, row.kind, row.baseUrl.trim(), row.apiKey.trim()].join("\u0000")
}

type TestState = { rev: number; result: "running" | { ok: boolean; error?: string } }

let rowSeq = 0
function newRowKey(): string {
  rowSeq += 1
  return `row-${rowSeq}`
}

function rowsFrom(providers: TenantAIProvider[]): Row[] {
  return providers.map((p) => ({
    key: newRowKey(),
    id: p.id,
    kind: p.kind,
    model: p.model,
    baseUrl: p.base_url,
    effort: p.effort ?? "",
    apiKey: "",
    apiKeySet: p.api_key_set,
    apiKeyHint: p.api_key_hint,
    storedKind: p.kind,
    storedBaseUrl: p.base_url,
    rev: 0,
  }))
}

// keepsStoredKey reports whether the row can save without a new key: it has
// one stored, for the same kind of provider at the same endpoint.
function keepsStoredKey(row: Row): boolean {
  return row.apiKeySet && row.kind === row.storedKind && row.baseUrl.trim() === row.storedBaseUrl
}

function inputOf(row: Row): TenantAIProviderInput {
  return {
    id: row.id || undefined,
    kind: row.kind,
    model: row.model.trim(),
    base_url: row.baseUrl.trim(),
    effort: row.effort,
    api_key: row.apiKey.trim(),
  }
}

// rowProblem is the first thing that keeps a row from being saved, as an
// i18n key, or null.
function rowProblem(row: Row): string | null {
  if (!row.model.trim()) return "aiVision.errors.modelRequired"
  if (!row.apiKey.trim() && !keepsStoredKey(row)) {
    return row.apiKeySet ? "aiVision.errors.keyAgain" : "aiVision.errors.keyRequired"
  }
  const url = row.baseUrl.trim()
  if (url && !/^https?:\/\/[^\s/]+/i.test(url)) return "aiVision.errors.badUrl"
  return null
}

// The settings the form edits: a tenant's (back office) or a group's (group
// settings). Both keep a revision, a mode and the providers in order.
export interface AIVisionFormData {
  revision: number
  mode: TenantAIVisionMode
  providers: TenantAIProvider[]
}

export interface AIVisionSaveVars {
  revision: number
  mode: TenantAIVisionMode
  providers: TenantAIProviderInput[]
  // Tenant only: whether its groups may set their own providers.
  groups_allowed?: boolean
}

export interface AIVisionFormProps<D extends AIVisionFormData> {
  data: D
  // The caller may change the settings.
  editable: boolean
  // Says which providers a scan uses now; shown above everything else.
  summary: ReactNode
  // When set, shown in place of the editor (the settings cannot be set here).
  blocked?: ReactNode
  // The i18n prefix of the mode labels: aiVision.mode (tenant) or
  // aiVision.groupMode (group).
  modeKeyPrefix: "aiVision.mode" | "aiVision.groupMode"
  // Tenant only: the stored "groups may set their own providers" choice,
  // edited with the rest of the form.
  groupsAllowed?: boolean
  save: {
    isPending: boolean
    mutate: (
      vars: AIVisionSaveVars,
      opts: { onSuccess: (saved: D) => void; onError: (err: unknown) => void }
    ) => void
  }
  test: { mutateAsync: (p: TenantAIProviderInput) => Promise<TenantAIProviderTestResult> }
  listModels: { mutateAsync: (p: TenantAIProviderInput) => Promise<TenantAIModelsResult> }
  // A refetch failed; the form and its edits stay, and the admin is told.
  refetchFailed: boolean
  onRetry: () => void
  testId: string
}

// AIVisionSettingsForm edits the AI scan settings of a tenant or a group
// (#3169): the mode (inherit, custom, off) and the providers a scan tries
// in order, falling back to the next one when a provider fails.
export function AIVisionSettingsForm<D extends AIVisionFormData>({
  data,
  editable: canEdit,
  summary,
  blocked,
  modeKeyPrefix,
  groupsAllowed: storedGroupsAllowed,
  save,
  test,
  listModels,
  refetchFailed,
  onRetry,
  testId,
}: AIVisionFormProps<D>) {
  const { t } = useTranslation("admin")
  const [rows, setRows] = useState<Row[]>(() => rowsFrom(data.providers))
  const [mode, setMode] = useState<TenantAIVisionMode>(data.mode ?? "inherit")
  const [groupsAllowed, setGroupsAllowed] = useState(storedGroupsAllowed ?? false)
  const [dirty, setDirty] = useState(false)
  // The revision the edits started from. It moves only when the form takes
  // the stored settings (loaded, or saved by this form), never on a refetch
  // under an edit, so a save over someone else's newer save is refused.
  const [editRevision, setEditRevision] = useState(data.revision ?? 0)
  const [tests, setTests] = useState<Record<string, TestState>>({})
  // The stored settings the form started from. When they change (a save
  // elsewhere, seen on a refetch), an untouched form takes them; a form with
  // edits keeps them and offers to load the stored ones.
  const [base, setBase] = useState(data)
  const [storedChanged, setStoredChanged] = useState(false)
  if (data !== base) {
    setBase(data)
    if (dirty) {
      if ((data.revision ?? 0) !== editRevision) setStoredChanged(true)
    } else {
      setRows(rowsFrom(data.providers))
      setMode(data.mode ?? "inherit")
      setGroupsAllowed(storedGroupsAllowed ?? false)
      setEditRevision(data.revision ?? 0)
      setTests({})
    }
  }
  // The models a row's provider offered, by row key, for the model field's
  // suggestions; "loading" while the list is on its way. Each list belongs to
  // the provider input it was asked with (kind, endpoint, key); a changed
  // input shows none, and a late answer for an old input is dropped.
  const [models, setModels] = useState<Record<string, ModelList>>({})
  const editable = canEdit && !blocked
  // Nothing changes while a save is on its way: its answer replaces the rows.
  const locked = !editable || save.isPending

  function update(key: string, patch: Partial<Row>) {
    setDirty(true)
    const row = rows.find((r) => r.key === key)
    // A change of what decides the models (id, kind, endpoint, key) drops
    // the row's model list; a list still on its way is then dropped when it
    // arrives (its generation is gone). A model edit keeps the list, so the
    // admin can filter it.
    if (row && providerIdentity({ ...row, ...patch }) !== providerIdentity(row)) {
      setModels((prev) => {
        if (!(key in prev)) return prev
        const next = { ...prev }
        delete next[key]
        return next
      })
    }
    setRows((prev) => prev.map((r) => (r.key === key ? { ...r, ...patch, rev: r.rev + 1 } : r)))
  }

  function move(index: number, by: number) {
    setDirty(true)
    setRows((prev) => {
      const next = [...prev]
      const [row] = next.splice(index, 1)
      next.splice(index + by, 0, row)
      return next
    })
  }

  function remove(key: string) {
    setDirty(true)
    setRows((prev) => prev.filter((r) => r.key !== key))
  }

  function add() {
    setDirty(true)
    setRows((prev) => [
      ...prev,
      {
        key: newRowKey(),
        id: "",
        kind: "anthropic",
        model: DEFAULT_MODEL.anthropic,
        baseUrl: "",
        effort: "",
        apiKey: "",
        apiKeySet: false,
        apiKeyHint: "",
        storedKind: "",
        storedBaseUrl: "",
        rev: 0,
      },
    ])
  }

  function reset() {
    setRows(rowsFrom(data.providers))
    setMode(data.mode ?? "inherit")
    setGroupsAllowed(storedGroupsAllowed ?? false)
    setEditRevision(data.revision ?? 0)
    setTests({})
    setDirty(false)
    setStoredChanged(false)
  }

  function chooseMode(next: string) {
    setDirty(true)
    setMode(next as TenantAIVisionMode)
  }

  const problems = rows.map(rowProblem)
  // Custom needs a usable provider; the other modes keep the rows as they
  // are and do not use them.
  // Every row is sent and checked in every mode, so a row with a problem
  // blocks a mode change too; in custom mode at least one row is needed.
  const allRowsValid = problems.every((p) => p === null)
  const rowsValid = allRowsValid && (mode !== "custom" || rows.length > 0)
  const canSave = editable && dirty && rowsValid && !save.isPending

  function onSave() {
    const vars: AIVisionSaveVars = { revision: editRevision, mode, providers: rows.map(inputOf) }
    if (storedGroupsAllowed !== undefined) vars.groups_allowed = groupsAllowed
    save.mutate(vars, {
      onSuccess: (saved) => {
        setRows(rowsFrom(saved.providers))
        setMode(saved.mode ?? "inherit")
        setEditRevision(saved.revision ?? 0)
        setTests({})
        setDirty(false)
        setStoredChanged(false)
        toast.success(t("aiVision.saved"))
      },
      onError: (err) => {
        toast.error(saveErrorMessage(err))
      },
    })
  }

  // A refused entry comes back as 422 admin.tenant.ai_provider_invalid with
  // the reason and the entry's position in meta.
  function saveErrorMessage(err: unknown): string {
    if (getServerErrorCode(err) === "group.ai_providers_not_allowed") {
      onRetry()
      return t("aiVision.group.notAllowed.detail")
    }
    if (getServerErrorCode(err) === "admin.tenant.ai_vision_conflict") {
      setStoredChanged(true)
      return t("aiVision.storedChanged.conflict")
    }
    if (getServerErrorCode(err) === "admin.tenant.ai_provider_invalid") {
      const meta = getServerErrorMeta(err) ?? {}
      const reason = t(`aiVision.errors.server.${meta.reason ?? "unknown"}`, {
        defaultValue: t("aiVision.errors.server.unknown"),
      })
      return meta.provider
        ? t("aiVision.errors.server.atProvider", { n: meta.provider, reason })
        : reason
    }
    return t("aiVision.saveError")
  }

  // The organization stopped letting groups set their own providers after
  // the form loaded: read the settings again, so the form shows that.
  function refusedByPolicy(err: unknown): boolean {
    if (getServerErrorCode(err) !== "group.ai_providers_not_allowed") return false
    onRetry()
    return true
  }

  function onLoadModels(row: Row) {
    const { key } = row
    const identity = providerIdentity(row)
    modelGen += 1
    const gen = modelGen
    const settle = (ids: string[], error?: string) =>
      setModels((prev) =>
        prev[key]?.gen === gen ? { ...prev, [key]: { gen, identity, ids, error } } : prev
      )
    setModels((prev) => ({ ...prev, [key]: { gen, identity, loading: true, ids: [] } }))
    listModels
      .mutateAsync(inputOf(row))
      .then((r) =>
        settle(
          r.models.map((m) => m.id),
          r.error
        )
      )
      .catch((err) => settle([], refusedByPolicy(err) ? "not_allowed" : "unavailable"))
  }

  // modelsFor is the row's model list, if it was asked with the row's
  // current provider input.
  function modelsFor(row: Row): ModelList | undefined {
    const m = models[row.key]
    return m && m.identity === providerIdentity(row) ? m : undefined
  }

  // Each test settles on its own (mutateAsync per call), and its result is
  // kept only while the row is at the revision that was tested.
  function onTest(row: Row) {
    const { key, rev } = row
    const settle = (result: TestState["result"]) =>
      setTests((prev) => (prev[key]?.rev === rev ? { ...prev, [key]: { rev, result } } : prev))
    setTests((prev) => ({ ...prev, [key]: { rev, result: "running" } }))
    test
      .mutateAsync(inputOf(row))
      .then(settle)
      .catch((err) =>
        settle({ ok: false, error: refusedByPolicy(err) ? "not_allowed" : "unavailable" })
      )
  }

  return (
    <div className="flex flex-col gap-4" data-testid={testId}>
      {summary}

      {refetchFailed ? (
        <Alert variant="destructive" data-testid="ai-vision-refetch-failed">
          <TriangleAlert className="size-4" />
          <AlertTitle>{t("aiVision.refetchFailed.title")}</AlertTitle>
          <AlertDescription className="flex flex-wrap items-center gap-3">
            {t("aiVision.refetchFailed.detail")}
            <Button type="button" variant="outline" size="sm" onClick={onRetry}>
              {t("aiVision.refetchFailed.retry")}
            </Button>
          </AlertDescription>
        </Alert>
      ) : null}

      {storedChanged ? (
        <Alert data-testid="ai-vision-stored-changed">
          <TriangleAlert className="size-4" />
          <AlertTitle>{t("aiVision.storedChanged.title")}</AlertTitle>
          <AlertDescription className="flex flex-wrap items-center gap-3">
            {t("aiVision.storedChanged.detail")}
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={reset}
              disabled={locked || (data.revision ?? 0) === editRevision}
            >
              {t("aiVision.storedChanged.load")}
            </Button>
          </AlertDescription>
        </Alert>
      ) : null}

      {blocked ? (
        blocked
      ) : (
        <>
          {storedGroupsAllowed !== undefined ? (
            <div className="flex items-start justify-between gap-4 rounded-xl border border-border bg-card px-4 py-3">
              <div className="flex flex-col gap-0.5">
                <Label htmlFor="ai-vision-groups-allowed">
                  {t("aiVision.groupsAllowed.label")}
                </Label>
                <p className="text-xs text-muted-foreground">{t("aiVision.groupsAllowed.hint")}</p>
              </div>
              <Switch
                id="ai-vision-groups-allowed"
                checked={groupsAllowed}
                disabled={locked}
                onCheckedChange={(v) => {
                  setDirty(true)
                  setGroupsAllowed(v)
                }}
                data-testid="ai-vision-groups-allowed"
              />
            </div>
          ) : null}
          <div className="rounded-xl border border-border bg-card px-4 py-3">
            <h3 className="mb-2 text-sm font-medium" id="ai-vision-mode-label">
              {t(`${modeKeyPrefix}.title`)}
            </h3>
            <RadioGroup
              value={mode}
              onValueChange={chooseMode}
              disabled={locked}
              aria-labelledby="ai-vision-mode-label"
              className="gap-3"
              data-testid="ai-vision-mode"
            >
              {(["inherit", "custom", "off"] as const).map((m) => (
                <div key={m} className="flex items-start gap-2">
                  <RadioGroupItem value={m} id={`ai-vision-mode-${m}`} className="mt-0.5" />
                  <Label
                    htmlFor={`ai-vision-mode-${m}`}
                    className="flex flex-col items-start gap-0.5"
                  >
                    <span>{t(`${modeKeyPrefix}.${m}.label`)}</span>
                    <span className="text-xs font-normal text-muted-foreground">
                      {t(`${modeKeyPrefix}.${m}.hint`)}
                    </span>
                  </Label>
                </div>
              ))}
            </RadioGroup>
          </div>
          {mode !== "custom" ? (
            editable && dirty ? (
              <div className="flex flex-wrap items-center justify-end gap-2">
                {!allRowsValid ? (
                  <p
                    className="mr-auto text-sm text-destructive"
                    data-testid="ai-vision-hidden-row-problem"
                  >
                    {t("aiVision.errors.hiddenRows")}
                  </p>
                ) : null}
                <Button type="button" variant="ghost" size="sm" onClick={reset} disabled={locked}>
                  {t("aiVision.discard")}
                </Button>
                <Button
                  type="button"
                  size="sm"
                  onClick={onSave}
                  disabled={!canSave}
                  data-testid="ai-vision-save"
                >
                  {save.isPending ? t("aiVision.saving") : t("aiVision.save")}
                </Button>
              </div>
            ) : null
          ) : (
            <div className="rounded-xl border border-border bg-card">
              <div className="flex flex-col gap-1 border-b border-border px-4 py-3">
                <h3 className="text-sm font-medium">{t("aiVision.providers.title")}</h3>
                <p className="text-sm text-muted-foreground">{t("aiVision.providers.hint")}</p>
              </div>

              {rows.length === 0 ? (
                <p
                  className="px-4 py-6 text-sm text-muted-foreground"
                  data-testid="ai-vision-no-providers"
                >
                  {t("aiVision.providers.emptyCustom")}
                </p>
              ) : (
                <ol className="flex flex-col divide-y divide-border">
                  {rows.map((row, index) => {
                    const problem = problems[index]
                    const state = tests[row.key]
                    const result = state && state.rev === row.rev ? state.result : undefined
                    return (
                      <li
                        key={row.key}
                        className="flex flex-col gap-3 px-4 py-4"
                        data-testid="ai-vision-provider-row"
                      >
                        <div className="flex items-center justify-between gap-2">
                          <div className="flex items-center gap-2">
                            <Badge variant="secondary">
                              {t("aiVision.providers.position", { n: index + 1 })}
                            </Badge>
                            {index === 0 ? (
                              <span className="text-xs text-muted-foreground">
                                {t("aiVision.providers.first")}
                              </span>
                            ) : (
                              <span className="text-xs text-muted-foreground">
                                {t("aiVision.providers.fallback")}
                              </span>
                            )}
                          </div>
                          {editable ? (
                            <div className="flex items-center gap-1">
                              <Button
                                type="button"
                                variant="ghost"
                                size="icon"
                                disabled={locked || index === 0}
                                onClick={() => move(index, -1)}
                                aria-label={t("aiVision.providers.moveUp")}
                              >
                                <ArrowUp className="size-4" />
                              </Button>
                              <Button
                                type="button"
                                variant="ghost"
                                size="icon"
                                disabled={locked || index === rows.length - 1}
                                onClick={() => move(index, 1)}
                                aria-label={t("aiVision.providers.moveDown")}
                              >
                                <ArrowDown className="size-4" />
                              </Button>
                              <Button
                                type="button"
                                variant="ghost"
                                size="icon"
                                disabled={locked}
                                onClick={() => remove(row.key)}
                                aria-label={t("aiVision.providers.remove")}
                              >
                                <Trash2 className="size-4" />
                              </Button>
                            </div>
                          ) : null}
                        </div>

                        <div className="grid gap-3 sm:grid-cols-2">
                          <div className="flex flex-col gap-1.5">
                            <Label htmlFor={`${row.key}-kind`}>{t("aiVision.fields.kind")}</Label>
                            <Select
                              value={row.kind}
                              disabled={locked}
                              onValueChange={(kind) =>
                                update(row.key, {
                                  kind,
                                  model:
                                    row.model === DEFAULT_MODEL[row.kind]
                                      ? (DEFAULT_MODEL[kind] ?? row.model)
                                      : row.model,
                                  effort: TENANT_AI_EFFORT_LEVELS[kind]?.includes(row.effort)
                                    ? row.effort
                                    : "",
                                })
                              }
                            >
                              <SelectTrigger id={`${row.key}-kind`} className="w-full">
                                <SelectValue />
                              </SelectTrigger>
                              <SelectContent>
                                {TENANT_AI_PROVIDER_KINDS.map((kind) => (
                                  <SelectItem key={kind} value={kind}>
                                    {t(`aiVision.kinds.${kind}`)}
                                  </SelectItem>
                                ))}
                              </SelectContent>
                            </Select>
                          </div>
                          <div className="flex flex-col gap-1.5">
                            <Label htmlFor={`${row.key}-model`}>{t("aiVision.fields.model")}</Label>
                            <div className="flex gap-2">
                              <SuggestInput
                                id={`${row.key}-model`}
                                value={row.model}
                                disabled={locked}
                                suggestions={modelSuggestions(row.model, modelsFor(row))}
                                onChange={(model) => update(row.key, { model })}
                                listTestId="ai-vision-model-suggestions"
                              />
                              {editable ? (
                                <Button
                                  type="button"
                                  variant="outline"
                                  size="sm"
                                  className="shrink-0 self-center"
                                  disabled={
                                    locked ||
                                    modelsFor(row)?.loading ||
                                    (!row.apiKey.trim() && !keepsStoredKey(row))
                                  }
                                  onClick={() => onLoadModels(row)}
                                  data-testid="ai-vision-load-models"
                                >
                                  {t("aiVision.models.load")}
                                </Button>
                              ) : null}
                            </div>
                            <ModelListStatus state={modelsFor(row)} />
                          </div>
                          <div className="flex flex-col gap-1.5">
                            <Label htmlFor={`${row.key}-key`}>{t("aiVision.fields.apiKey")}</Label>
                            <Input
                              id={`${row.key}-key`}
                              // A text field drawn with dots: a password field
                              // makes browsers and password managers treat the
                              // whole form as a login and offer saved logins in
                              // the model field.
                              type="text"
                              autoComplete="off"
                              spellCheck={false}
                              autoCapitalize="off"
                              autoCorrect="off"
                              data-1p-ignore=""
                              data-lpignore="true"
                              data-bwignore=""
                              data-form-type="other"
                              className="[-webkit-text-security:disc]"
                              value={row.apiKey}
                              disabled={locked}
                              placeholder={
                                row.apiKeySet
                                  ? t("aiVision.fields.apiKeyStored", {
                                      hint: row.apiKeyHint || "…",
                                    })
                                  : ""
                              }
                              onChange={(e) => update(row.key, { apiKey: e.target.value })}
                            />
                            <p className="text-xs text-muted-foreground">
                              {row.apiKeySet
                                ? t("aiVision.fields.apiKeyKeep")
                                : t("aiVision.fields.apiKeyNew")}
                            </p>
                          </div>
                          <div className="flex flex-col gap-1.5">
                            <Label htmlFor={`${row.key}-url`}>{t("aiVision.fields.baseUrl")}</Label>
                            <Input
                              id={`${row.key}-url`}
                              value={row.baseUrl}
                              disabled={locked}
                              placeholder={t("aiVision.fields.baseUrlPlaceholder")}
                              onChange={(e) => update(row.key, { baseUrl: e.target.value })}
                            />
                          </div>
                          <div className="flex flex-col gap-1.5">
                            <Label htmlFor={`${row.key}-effort`}>
                              {t("aiVision.fields.effort")}
                            </Label>
                            <Select
                              value={row.effort || "default"}
                              disabled={locked}
                              onValueChange={(v) =>
                                update(row.key, { effort: v === "default" ? "" : v })
                              }
                            >
                              <SelectTrigger
                                id={`${row.key}-effort`}
                                className="w-full"
                                data-testid="ai-vision-effort"
                              >
                                <SelectValue />
                              </SelectTrigger>
                              <SelectContent>
                                <SelectItem value="default">
                                  {t("aiVision.fields.effortDefault")}
                                </SelectItem>
                                {(TENANT_AI_EFFORT_LEVELS[row.kind] ?? []).map((level) => (
                                  <SelectItem key={level} value={level}>
                                    {t(`aiVision.efforts.${level}`)}
                                  </SelectItem>
                                ))}
                              </SelectContent>
                            </Select>
                            <p className="text-xs text-muted-foreground">
                              {t("aiVision.fields.effortHint")}
                            </p>
                          </div>
                        </div>

                        <div className="flex flex-wrap items-center justify-between gap-2">
                          <div className="text-sm" aria-live="polite">
                            {problem ? (
                              <span className="text-destructive">{t(problem)}</span>
                            ) : result === "running" ? (
                              <span className="text-muted-foreground">
                                {t("aiVision.test.running")}
                              </span>
                            ) : result?.ok ? (
                              <span
                                className="inline-flex items-center gap-1.5 text-status-active"
                                data-testid="ai-vision-test-ok"
                              >
                                <CircleCheck className="size-4" />
                                {t("aiVision.test.ok")}
                              </span>
                            ) : result ? (
                              <span
                                className="inline-flex items-center gap-1.5 text-destructive"
                                data-testid="ai-vision-test-failed"
                              >
                                <TriangleAlert className="size-4" />
                                {t(`aiVision.test.errors.${result.error ?? "unavailable"}`)}
                              </span>
                            ) : null}
                          </div>
                          {editable ? (
                            <Button
                              type="button"
                              variant="outline"
                              size="sm"
                              disabled={locked || problem !== null || result === "running"}
                              onClick={() => onTest(row)}
                            >
                              {t("aiVision.test.button")}
                            </Button>
                          ) : null}
                        </div>
                      </li>
                    )
                  })}
                </ol>
              )}

              {editable ? (
                <div className="flex flex-wrap items-center justify-between gap-2 border-t border-border px-4 py-3">
                  <Button
                    type="button"
                    variant="outline"
                    size="sm"
                    onClick={add}
                    disabled={locked || rows.length >= MAX_PROVIDERS}
                    data-testid="ai-vision-add-provider"
                  >
                    <Plus className="size-4" />
                    {t("aiVision.providers.add")}
                  </Button>
                  <div className="flex items-center gap-2">
                    <Button
                      type="button"
                      variant="ghost"
                      size="sm"
                      onClick={reset}
                      disabled={locked || !dirty}
                    >
                      {t("aiVision.discard")}
                    </Button>
                    <Button
                      type="button"
                      size="sm"
                      onClick={onSave}
                      disabled={!canSave}
                      data-testid="ai-vision-save"
                    >
                      {save.isPending ? t("aiVision.saving") : t("aiVision.save")}
                    </Button>
                  </div>
                </div>
              ) : null}
            </div>
          )}
        </>
      )}
    </div>
  )
}

// modelSuggestions is the part of a loaded model list to offer for the
// model as typed: all of it while the field is empty or holds a listed
// model, so another one is easy to pick, otherwise the ids that contain
// the typed text.
function modelSuggestions(model: string, list: ModelList | undefined): string[] {
  if (!list || list.loading) return []
  const typed = model.trim().toLowerCase()
  if (typed === "" || list.ids.some((id) => id.toLowerCase() === typed)) return list.ids
  return list.ids.filter((id) => id.toLowerCase().includes(typed))
}

// ModelListStatus says how a row's model list went.
function ModelListStatus({ state }: { state: ModelList | undefined }) {
  const { t } = useTranslation("admin")
  if (!state) return null
  if (state.loading) {
    return <p className="text-xs text-muted-foreground">{t("aiVision.models.loading")}</p>
  }
  if (state.error) {
    return (
      <p className="text-xs text-destructive" data-testid="ai-vision-models-failed">
        {t(`aiVision.test.errors.${state.error}`)}
      </p>
    )
  }
  return (
    <p className="text-xs text-muted-foreground" data-testid="ai-vision-models-loaded">
      {t("aiVision.models.loaded", { count: state.ids.length })}
    </p>
  )
}
