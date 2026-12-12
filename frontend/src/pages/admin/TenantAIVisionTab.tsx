import { useState } from "react"
import {
  ArrowDown,
  ArrowUp,
  CircleCheck,
  Plus,
  Sparkles,
  Trash2,
  TriangleAlert,
} from "lucide-react"
import { useTranslation } from "react-i18next"
import { toast } from "sonner"

import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import {
  TENANT_AI_PROVIDER_KINDS,
  type TenantAIProvider,
  type TenantAIProviderInput,
  type TenantAIVision,
} from "@/features/admin/api"
import {
  useAdminTenantAIVision,
  useSaveAdminTenantAIVision,
  useTestAdminTenantAIProvider,
} from "@/features/admin/hooks"
import { getServerErrorCode, getServerErrorMeta } from "@/lib/server-error"

// The most providers a tenant may list; the server refuses more.
const MAX_PROVIDERS = 5

const DEFAULT_MODEL: Record<string, string> = {
  anthropic: "claude-sonnet-5-5",
  openai: "gpt-4o",
}

// A provider row as the form holds it. `key` is the React key; `id` is the
// stored id (empty for a new row). `apiKey` is what the admin typed: empty
// keeps the stored key.
interface Row {
  key: string
  id: string
  kind: string
  model: string
  baseUrl: string
  apiKey: string
  apiKeySet: boolean
  apiKeyHint: string
}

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
    apiKey: "",
    apiKeySet: p.api_key_set,
    apiKeyHint: p.api_key_hint,
  }))
}

function inputOf(row: Row): TenantAIProviderInput {
  return {
    id: row.id || undefined,
    kind: row.kind,
    model: row.model.trim(),
    base_url: row.baseUrl.trim(),
    api_key: row.apiKey.trim(),
  }
}

// rowProblem is the first thing that keeps a row from being saved, as an
// i18n key, or null.
function rowProblem(row: Row): string | null {
  if (!row.model.trim()) return "aiVision.errors.modelRequired"
  if (!row.apiKeySet && !row.apiKey.trim()) return "aiVision.errors.keyRequired"
  const url = row.baseUrl.trim()
  if (url && !/^https?:\/\/[^\s/]+/i.test(url)) return "aiVision.errors.badUrl"
  return null
}

interface TenantAIVisionTabProps {
  tenantId: string
  canManage: boolean
}

// TenantAIVisionTab shows and edits a tenant's own AI scan providers
// (#3169). A tenant with providers uses them, in the listed order, falling
// back to the next one when a provider fails; without them it uses the
// server's provider; with neither, AI scanning is off for the tenant.
export function TenantAIVisionTab({ tenantId, canManage }: TenantAIVisionTabProps) {
  const { t } = useTranslation("admin")
  const query = useAdminTenantAIVision(tenantId)

  if (query.isError) {
    return (
      <div className="rounded-xl border border-destructive/30 bg-destructive/5 p-6 text-sm text-destructive">
        {t("aiVision.loadError")}
      </div>
    )
  }
  if (query.isLoading || !query.data) {
    return (
      <div className="rounded-xl border border-border bg-card p-6 text-sm text-muted-foreground">
        {t("aiVision.loading")}
      </div>
    )
  }
  // The form starts from the stored rows; new stored rows (a save in another
  // tab, say) start it again.
  const version = query.data.providers
    .map((p) => `${p.id}:${p.kind}:${p.model}:${p.base_url}:${p.api_key_hint}`)
    .join("|")
  return (
    <TenantAIVisionForm key={version} tenantId={tenantId} data={query.data} canManage={canManage} />
  )
}

function TenantAIVisionForm({
  tenantId,
  data,
  canManage,
}: {
  tenantId: string
  data: TenantAIVision
  canManage: boolean
}) {
  const { t } = useTranslation("admin")
  const [rows, setRows] = useState<Row[]>(() => rowsFrom(data.providers))
  const [dirty, setDirty] = useState(false)
  const [tests, setTests] = useState<Record<string, { ok: boolean; error?: string } | "running">>(
    {}
  )
  const save = useSaveAdminTenantAIVision(tenantId)
  const test = useTestAdminTenantAIProvider(tenantId)
  const editable = canManage && data.tenant_providers_allowed

  function update(key: string, patch: Partial<Row>) {
    setDirty(true)
    setRows((prev) => prev.map((r) => (r.key === key ? { ...r, ...patch } : r)))
    setTests((prev) => {
      const next = { ...prev }
      delete next[key]
      return next
    })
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
        apiKey: "",
        apiKeySet: false,
        apiKeyHint: "",
      },
    ])
  }

  function reset() {
    setRows(rowsFrom(data.providers))
    setTests({})
    setDirty(false)
  }

  const problems = rows.map(rowProblem)
  const canSave = editable && dirty && problems.every((p) => p === null) && !save.isPending

  function onSave() {
    save.mutate(rows.map(inputOf), {
      onSuccess: (saved) => {
        setRows(rowsFrom(saved.providers))
        setTests({})
        setDirty(false)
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

  function onTest(row: Row) {
    setTests((prev) => ({ ...prev, [row.key]: "running" }))
    test.mutate(inputOf(row), {
      onSuccess: (result) => setTests((prev) => ({ ...prev, [row.key]: result })),
      onError: () =>
        setTests((prev) => ({ ...prev, [row.key]: { ok: false, error: "unavailable" } })),
    })
  }

  return (
    <div className="flex flex-col gap-4" data-testid="admin-tenant-ai-vision">
      <SourceSummary data={data} />

      {!data.tenant_providers_allowed ? (
        <p className="text-sm text-muted-foreground" data-testid="ai-vision-tenant-providers-off">
          {t("aiVision.tenantProvidersOff")}
        </p>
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
              {data.server
                ? t("aiVision.providers.emptyWithServer")
                : t("aiVision.providers.emptyNoServer")}
            </p>
          ) : (
            <ol className="flex flex-col divide-y divide-border">
              {rows.map((row, index) => {
                const problem = problems[index]
                const result = tests[row.key]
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
                            disabled={index === 0}
                            onClick={() => move(index, -1)}
                            aria-label={t("aiVision.providers.moveUp")}
                          >
                            <ArrowUp className="size-4" />
                          </Button>
                          <Button
                            type="button"
                            variant="ghost"
                            size="icon"
                            disabled={index === rows.length - 1}
                            onClick={() => move(index, 1)}
                            aria-label={t("aiVision.providers.moveDown")}
                          >
                            <ArrowDown className="size-4" />
                          </Button>
                          <Button
                            type="button"
                            variant="ghost"
                            size="icon"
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
                          disabled={!editable}
                          onValueChange={(kind) =>
                            update(row.key, {
                              kind,
                              model:
                                row.model === DEFAULT_MODEL[row.kind]
                                  ? (DEFAULT_MODEL[kind] ?? row.model)
                                  : row.model,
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
                        <Input
                          id={`${row.key}-model`}
                          value={row.model}
                          disabled={!editable}
                          onChange={(e) => update(row.key, { model: e.target.value })}
                        />
                      </div>
                      <div className="flex flex-col gap-1.5">
                        <Label htmlFor={`${row.key}-key`}>{t("aiVision.fields.apiKey")}</Label>
                        <Input
                          id={`${row.key}-key`}
                          type="password"
                          autoComplete="off"
                          value={row.apiKey}
                          disabled={!editable}
                          placeholder={
                            row.apiKeySet
                              ? t("aiVision.fields.apiKeyStored", { hint: row.apiKeyHint || "…" })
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
                          disabled={!editable}
                          placeholder={t("aiVision.fields.baseUrlPlaceholder")}
                          onChange={(e) => update(row.key, { baseUrl: e.target.value })}
                        />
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
                            className="inline-flex items-center gap-1.5 text-emerald-700 dark:text-emerald-400"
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
                          disabled={problem !== null || result === "running"}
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
                disabled={rows.length >= MAX_PROVIDERS}
                data-testid="ai-vision-add-provider"
              >
                <Plus className="size-4" />
                {t("aiVision.providers.add")}
              </Button>
              <div className="flex items-center gap-2">
                <Button type="button" variant="ghost" size="sm" onClick={reset} disabled={!dirty}>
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
    </div>
  )
}

// SourceSummary says which providers a scan of this tenant uses now.
function SourceSummary({ data }: { data: TenantAIVision }) {
  const { t } = useTranslation("admin")
  if (data.source === "none") {
    return (
      <Alert variant="destructive" data-testid="ai-vision-source-none">
        <TriangleAlert className="size-4" />
        <AlertTitle>{t("aiVision.source.none.title")}</AlertTitle>
        <AlertDescription>{t("aiVision.source.none.detail")}</AlertDescription>
      </Alert>
    )
  }
  if (data.source === "server") {
    return (
      <Alert data-testid="ai-vision-source-server">
        <Sparkles className="size-4" />
        <AlertTitle>{t("aiVision.source.server.title")}</AlertTitle>
        <AlertDescription>
          {t("aiVision.source.server.detail", {
            kind: data.server?.kind ?? "",
            model: data.server?.model ?? "",
          })}
        </AlertDescription>
      </Alert>
    )
  }
  return (
    <Alert data-testid="ai-vision-source-tenant">
      <Sparkles className="size-4" />
      <AlertTitle>{t("aiVision.source.tenant.title", { count: data.providers.length })}</AlertTitle>
      <AlertDescription>
        {data.server
          ? t("aiVision.source.tenant.detailWithServer", {
              kind: data.server.kind,
              model: data.server.model,
            })
          : t("aiVision.source.tenant.detail")}
      </AlertDescription>
    </Alert>
  )
}
