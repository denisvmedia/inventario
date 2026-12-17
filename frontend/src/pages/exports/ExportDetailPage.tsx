import { ArrowLeft, Download, Loader2, RotateCcw, Trash2 } from "lucide-react"
import { useTranslation } from "react-i18next"
import { Link, useNavigate, useParams } from "react-router-dom"

import { ExportStatusBadge } from "@/components/exports/ExportStatusBadge"
import { RestoreHistoryList } from "@/components/exports/RestoreHistoryList"
import { ScopeDocsLink } from "@/components/exports/ScopeDocsLink"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { Page, PageHeader } from "@/components/ui/page"
import { Skeleton } from "@/components/ui/skeleton"
import { type Export } from "@/features/export/api"
import {
  useDeleteExport,
  useDownloadExport,
  useExport,
  useExportRestores,
} from "@/features/export/hooks"
import { useGroupMigrationLock } from "@/features/currency-migration/lock"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useAppToast } from "@/hooks/useAppToast"
import { useConfirm } from "@/hooks/useConfirm"
import { formatBytes, formatDateTime } from "@/lib/intl"
import { parseServerError } from "@/lib/server-error"

export function ExportDetailPage() {
  const { t } = useTranslation(["exports", "common"])
  const params = useParams()
  const navigate = useNavigate()
  const toast = useAppToast()
  const confirm = useConfirm()
  const { currentGroup } = useCurrentGroup()
  const migrationLock = useGroupMigrationLock()
  const groupReady = !!currentGroup
  const slug = currentGroup?.slug ?? ""
  const exportId = params.id

  const exportQuery = useExport(exportId, { enabled: groupReady && !!exportId })
  const restoresQuery = useExportRestores(exportId, { enabled: groupReady && !!exportId })
  const deleteMutation = useDeleteExport()
  const downloadMutation = useDownloadExport()

  const exp = exportQuery.data
  const isCompleted = exp?.status === "completed"
  const isDeleted = !!exp?.deleted_at

  async function onDelete() {
    if (!exp) return
    const ok = await confirm({
      title: t("exports:removal.confirmTitle"),
      description: t("exports:removal.confirmDescription"),
      confirmLabel: t("exports:removal.confirmAction"),
      cancelLabel: t("exports:removal.confirmCancel"),
      destructive: true,
    })
    if (!ok) return
    try {
      await deleteMutation.mutateAsync(exp.id)
      toast.success(t("exports:removal.success"))
      navigate(`/g/${encodeURIComponent(slug)}/exports`)
    } catch (err) {
      // Surface BE-side JSON:API detail (e.g. "export still has an active
      // restore in progress") instead of the bare HTTP wrapper.
      const message = parseServerError(err, String(err))
      toast.error(t("exports:errors.deleteFailed", { error: message }))
    }
  }

  async function onDownload() {
    if (!exp) return
    try {
      await downloadMutation.mutateAsync(exp.id)
    } catch (err) {
      toast.error(t("exports:errors.downloadFailed", { error: parseServerError(err, String(err)) }))
    }
  }

  if (!groupReady || exportQuery.isLoading) {
    return (
      <Page width="narrow" className="gap-4" data-testid="page-export-detail-loading">
        <RouteTitle title={t("exports:detail.title")} />
        <Skeleton className="h-8 w-1/2" />
        <Skeleton className="h-32 w-full" />
        <Skeleton className="h-24 w-full" />
      </Page>
    )
  }

  if (exportQuery.isError || !exp) {
    return (
      <Page width="narrow" className="gap-4" data-testid="page-export-detail-not-found">
        <RouteTitle title={t("exports:detail.title")} />
        <Alert variant="destructive">
          <AlertTitle>{t("exports:detail.notFound")}</AlertTitle>
          {exportQuery.error instanceof Error && (
            <AlertDescription>{exportQuery.error.message}</AlertDescription>
          )}
        </Alert>
        <Button asChild variant="outline" className="self-start">
          <Link to={`/g/${encodeURIComponent(slug)}/exports`}>
            <ArrowLeft className="mr-1.5 size-4" aria-hidden="true" />
            {t("exports:list.title")}
          </Link>
        </Button>
      </Page>
    )
  }

  const note = scopeNote(exp, t)

  return (
    <Page width="narrow" data-testid="page-export-detail">
      <RouteTitle title={t("exports:detail.title")} />
      <PageHeader
        size="detail"
        title={
          <span className="inline-flex flex-wrap items-center gap-2">
            <span>{t("exports:detail.title")}</span>
            {exp.status && <ExportStatusBadge status={exp.status} />}
            {exp.imported && <Badge variant="secondary">{t("exports:list.imported")}</Badge>}
            {isDeleted && <Badge variant="destructive">{t("exports:list.deletedBadge")}</Badge>}
          </span>
        }
        subtitle={exp.description?.trim() || t("exports:detail.noDescription")}
        subtitleClassName="max-w-prose text-sm"
        backLink={
          <Link
            to={`/g/${encodeURIComponent(slug)}/exports`}
            className="inline-flex items-center gap-1.5 text-muted-foreground hover:text-foreground transition-colors"
          >
            <ArrowLeft className="size-4" aria-hidden="true" />
            {t("exports:list.title")}
          </Link>
        }
        actions={
          <>
            <Button
              type="button"
              variant="outline"
              onClick={onDownload}
              disabled={!isCompleted || isDeleted || downloadMutation.isPending}
              data-testid="export-detail-download"
            >
              {downloadMutation.isPending ? (
                <Loader2 className="mr-1.5 size-4 animate-spin" aria-hidden="true" />
              ) : (
                <Download className="mr-1.5 size-4" aria-hidden="true" />
              )}
              {t("exports:actions.download")}
            </Button>
            <Button
              asChild
              disabled={!isCompleted || isDeleted || migrationLock.locked}
              aria-disabled={!isCompleted || isDeleted || migrationLock.locked || undefined}
              title={migrationLock.locked ? t("errors:lockedDuringMigration") : undefined}
            >
              <Link
                to={`/g/${encodeURIComponent(slug)}/exports/${encodeURIComponent(exp.id)}/restore`}
                data-testid="export-detail-restore"
              >
                <RotateCcw className="mr-1.5 size-4" aria-hidden="true" />
                {t("exports:actions.restore")}
              </Link>
            </Button>
            <Button
              variant="ghost"
              type="button"
              onClick={onDelete}
              disabled={isDeleted}
              data-testid="export-detail-delete"
              aria-label={t("exports:actions.delete")}
            >
              <Trash2 className="size-4" aria-hidden="true" />
            </Button>
          </>
        }
      />

      {exp.imported && (
        <Alert data-testid="export-detail-imported-banner">
          <AlertDescription>{t("exports:detail.imported")}</AlertDescription>
        </Alert>
      )}
      {exp.status === "failed" && exp.error_message && (
        <Alert variant="destructive">
          <AlertTitle>{t("exports:detail.errorMessage")}</AlertTitle>
          <AlertDescription>{exp.error_message}</AlertDescription>
        </Alert>
      )}

      <section className="grid gap-4 sm:grid-cols-2" data-testid="export-detail-stats">
        <Stat
          label={t("exports:detail.group")}
          value={currentGroup?.name ?? ""}
          testId="export-detail-group"
        />
        <Stat
          label={t("exports:detail.scope")}
          value={scopeLabel(exp, t)}
          testId="export-detail-scope"
        />
        <Stat
          label={t("exports:detail.createdAt")}
          value={exp.created_date ? formatDateTime(exp.created_date) : "—"}
        />
        <Stat
          label={
            exp.status === "failed" ? t("exports:detail.failedAt") : t("exports:detail.completedAt")
          }
          value={exp.completed_date ? formatDateTime(exp.completed_date) : "—"}
        />
        <Stat label={t("exports:detail.totalSize")} value={formatBytes(exp.file_size ?? 0)} />
        <Stat
          label={t("exports:detail.binaryDataSize")}
          value={formatBytes(exp.binary_data_size ?? 0)}
        />
        <Stat
          label={t("exports:detail.fileContents")}
          value={fileContentsLabel(exp, t)}
          testId="export-detail-file-contents"
        />
      </section>

      {note && (
        <div
          className="flex flex-col gap-1 text-sm text-muted-foreground"
          data-testid="export-detail-scope-note"
        >
          <p>{note}</p>
          <ScopeDocsLink testId="export-detail-scope-link" />
        </div>
      )}

      <section
        className="grid gap-3 rounded-md border bg-muted/20 p-4 sm:grid-cols-4"
        data-testid="export-detail-counts"
      >
        <Count label={t("exports:scope.locations")} value={exp.location_count ?? 0} />
        <Count label={t("exports:scope.areas")} value={exp.area_count ?? 0} />
        <Count label={t("exports:scope.commodities")} value={exp.commodity_count ?? 0} />
        <Count label={t("exports:scope.files")} value={exp.file_count ?? 0} />
      </section>

      <section className="flex flex-col gap-3" data-testid="export-detail-restores">
        <h2 className="text-lg font-semibold">{t("exports:detail.restoreHistory")}</h2>
        <RestoreHistoryList
          exportId={exp.id}
          groupSlug={slug}
          loading={restoresQuery.isLoading}
          restores={restoresQuery.data?.restores ?? []}
        />
      </section>
    </Page>
  )
}

function Stat({ label, value, testId }: { label: string; value: string; testId?: string }) {
  return (
    <div className="flex flex-col gap-1" data-testid={testId}>
      <span className="text-xs uppercase text-muted-foreground">{label}</span>
      <span className="text-sm font-medium">{value}</span>
    </div>
  )
}

function Count({ label, value }: { label: string; value: number }) {
  return (
    <div className="flex flex-col gap-0.5 text-center">
      <span className="text-2xl font-semibold tabular-nums">{value}</span>
      <span className="text-xs text-muted-foreground">{label}</span>
    </div>
  )
}

function scopeLabel(exp: Export, t: ReturnType<typeof useTranslation>["t"]): string {
  if (exp.type === "selected_items") {
    return t("exports:detail.scopeSelectedItems", { count: exp.selected_items?.length ?? 0 })
  }
  return t(`exports:scope.${exp.type ?? "full_database"}`, {
    defaultValue: t("exports:scope.full_database"),
  })
}

// fileContentsLabel says whether the archive holds the contents of files.
// It reads the size of the file data the archive took in, not the
// include_file_data flag: the .inb exporter bundles every file in scope
// whatever the flag said, so a backup made with it off still holds them.
function fileContentsLabel(exp: Export, t: ReturnType<typeof useTranslation>["t"]): string {
  if (exp.status !== "completed") return "—"
  return (exp.binary_data_size ?? 0) > 0
    ? t("exports:detail.fileContentsIncluded")
    : t("exports:detail.fileContentsNone")
}

// scopeNote says what the backup holds beyond the counts: drafts and
// standalone files come with a full group backup only. An imported backup
// carries no scope of its own, so it gets no note.
function scopeNote(exp: Export, t: ReturnType<typeof useTranslation>["t"]): string | null {
  if (exp.type === "selected_items") return t("exports:detail.scopeNoteSelected")
  if (exp.type === "imported" || exp.imported) return null
  return t("exports:detail.scopeNoteFull")
}
