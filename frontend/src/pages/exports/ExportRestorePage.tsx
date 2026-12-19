import { ArrowLeft, Loader2, RotateCcw, Upload, XCircle } from "lucide-react"
import { useId, useState } from "react"
import { useTranslation } from "react-i18next"
import { Link, useNavigate, useParams } from "react-router-dom"

import {
  RestoreOptionsForm,
  type RestoreOptionsFormValue,
} from "@/components/exports/RestoreOptionsForm"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import { Page, PageHeader } from "@/components/ui/page"
import { Skeleton } from "@/components/ui/skeleton"
import { useGroupMigrationLock } from "@/features/currency-migration/lock"
import { isExportTerminal } from "@/features/export/api"
import { useCreateRestore, useExport } from "@/features/export/hooks"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useAppToast } from "@/hooks/useAppToast"
import { parseServerError } from "@/lib/server-error"

const defaultState: RestoreOptionsFormValue = {
  description: "",
  strategy: "merge_add",
  dry_run: true,
}

export function ExportRestorePage() {
  const { t } = useTranslation(["exports", "common"])
  const params = useParams()
  const navigate = useNavigate()
  const toast = useAppToast()
  const { currentGroup } = useCurrentGroup()
  const groupReady = !!currentGroup
  const slug = currentGroup?.slug ?? ""
  const exportId = params.id ?? ""
  const migrationLock = useGroupMigrationLock()

  const exportQuery = useExport(exportId, { enabled: groupReady && !!exportId })
  const createRestoreMutation = useCreateRestore()
  const [state, setState] = useState<RestoreOptionsFormValue>(defaultState)
  const waitingDescriptionId = useId()

  const exp = exportQuery.data
  const groupHref = `/g/${encodeURIComponent(slug)}`
  const detailHref = `${groupHref}/exports/${encodeURIComponent(exportId)}`
  const isPending = createRestoreMutation.isPending
  const isDestructive = state.strategy === "full_replace"

  // The server restores only a completed export. An uploaded backup starts
  // as pending and is completed or failed by the import worker once it has
  // verified the signature and read the manifest; useExport polls the
  // export until then, so the form waits here instead of answering a
  // click with a 400.
  const status = exp?.status
  const isReady = status === "completed"
  const isFailed = status === "failed"
  const isWaiting = !!exp && !isExportTerminal(status)

  // A check that finishes while the user waits is announced, not only shown
  // by the alert going away and the button becoming enabled.
  const [seenStatus, setSeenStatus] = useState(status)
  const [announcement, setAnnouncement] = useState("")
  if (status !== seenStatus) {
    setSeenStatus(status)
    if (status === "completed" && seenStatus && !isExportTerminal(seenStatus)) {
      setAnnouncement(t("exports:restore.waiting.ready"))
    }
  }

  function onSubmit(e: React.FormEvent) {
    e.preventDefault()
    if (!isReady) return
    // Use mutate({ onSuccess }) instead of `await mutateAsync` —
    // navigate() inside an async-callback after `await` was dropping
    // under load on CI (same flake class as the wizard step-3 fix on
    // ExportNewPage). Per-call onSuccess fires reliably.
    createRestoreMutation.mutate(
      {
        exportId,
        req: {
          description: state.description,
          options: {
            strategy: state.strategy,
            dry_run: state.dry_run,
          },
        },
      },
      {
        onSuccess: () => {
          toast.success(
            state.dry_run ? t("exports:restore.successDryRun") : t("exports:restore.success")
          )
          navigate(detailHref)
        },
        onError: (err) => {
          // Surface the BE's JSON:API `errors[].detail` (or `.title`) — same
          // anti-pattern fix as ExportNewPage. The bare HTTP wrapper hid the
          // actual reason behind "Request to /api/... failed with 422".
          const message = parseServerError(err, String(err))
          toast.error(t("exports:errors.restoreCreateFailed", { error: message }))
        },
      }
    )
  }

  if (!groupReady || exportQuery.isLoading) {
    return (
      <Page width="narrow" className="gap-4" data-testid="page-export-restore-loading">
        <RouteTitle title={t("exports:restore.title")} />
        <Skeleton className="h-8 w-1/2" />
        <Skeleton className="h-64 w-full" />
      </Page>
    )
  }

  if (!exp) {
    return (
      <Page width="narrow" className="gap-4" data-testid="page-export-restore-not-found">
        <RouteTitle title={t("exports:restore.title")} />
        <Alert variant="destructive">
          <AlertTitle>{t("exports:detail.notFound")}</AlertTitle>
        </Alert>
        <Button asChild variant="outline" className="self-start">
          <Link to={`${groupHref}/exports`}>{t("exports:list.title")}</Link>
        </Button>
      </Page>
    )
  }

  return (
    <Page width="narrow" data-testid="page-export-restore">
      <RouteTitle title={t("exports:restore.title")} />
      <PageHeader
        size="detail"
        title={t("exports:restore.title")}
        subtitle={t("exports:restore.intro")}
        subtitleClassName="max-w-prose text-sm"
        backLink={
          <Link
            to={detailHref}
            className="inline-flex items-center gap-1.5 text-muted-foreground hover:text-foreground transition-colors"
          >
            <ArrowLeft className="size-4" aria-hidden="true" />
            {t("exports:detail.title")}
          </Link>
        }
      />

      <p className="sr-only" role="status" data-testid="restore-ready-announcement">
        {announcement}
      </p>

      {isFailed ? (
        <div className="flex max-w-2xl flex-col gap-4" data-testid="restore-unavailable">
          <Alert variant="destructive" data-testid="restore-check-failed">
            <XCircle aria-hidden="true" />
            <AlertTitle>
              {exp.imported
                ? t("exports:restore.failed.importTitle")
                : t("exports:restore.failed.exportTitle")}
            </AlertTitle>
            <AlertDescription>
              {exp.error_message && (
                <p className="break-words" data-testid="restore-check-failed-reason">
                  {exp.error_message}
                </p>
              )}
              <p>
                {exp.imported
                  ? t("exports:restore.failed.importHint")
                  : t("exports:restore.failed.exportHint")}
              </p>
            </AlertDescription>
          </Alert>
          <div className="flex flex-wrap gap-2">
            {exp.imported && (
              <Button asChild variant="outline">
                <Link to={`${groupHref}/exports/import`} data-testid="restore-import-again">
                  <Upload className="mr-1.5 size-4" aria-hidden="true" />
                  {t("exports:actions.import")}
                </Link>
              </Button>
            )}
            <Button asChild variant="outline">
              <Link to={`${groupHref}/exports`} data-testid="restore-back-to-list">
                <ArrowLeft className="mr-1.5 size-4" aria-hidden="true" />
                {t("exports:list.title")}
              </Link>
            </Button>
          </div>
        </div>
      ) : (
        <form
          onSubmit={onSubmit}
          className="flex max-w-2xl flex-col gap-6"
          data-testid="restore-form"
        >
          {isWaiting && (
            // role="status": the check is progress, not an error, and must not
            // interrupt a screen reader the way the default role="alert" does.
            <Alert role="status" data-testid="restore-waiting">
              <Loader2 className="animate-spin" aria-hidden="true" />
              <AlertTitle>
                {exp.imported
                  ? t("exports:restore.waiting.importTitle")
                  : t("exports:restore.waiting.exportTitle")}
              </AlertTitle>
              <AlertDescription id={waitingDescriptionId}>
                {exp.imported
                  ? t("exports:restore.waiting.importDescription")
                  : t("exports:restore.waiting.exportDescription")}
              </AlertDescription>
            </Alert>
          )}

          <RestoreOptionsForm value={state} onChange={setState} disabled={isPending} />

          <div className="flex flex-wrap justify-end gap-2">
            <Button asChild variant="ghost" type="button">
              <Link to={detailHref}>{t("exports:wizard.cancel")}</Link>
            </Button>
            <Button
              type="submit"
              variant={isDestructive && !state.dry_run ? "destructive" : "default"}
              disabled={isPending || !isReady || !state.description.trim() || migrationLock.locked}
              title={migrationLock.locked ? t("errors:lockedDuringMigration") : undefined}
              aria-disabled={migrationLock.locked || undefined}
              aria-describedby={isWaiting ? waitingDescriptionId : undefined}
              data-testid="restore-submit"
              className="gap-2"
            >
              {isPending ? (
                <Loader2 className="size-4 animate-spin" aria-hidden="true" />
              ) : (
                <RotateCcw className="size-4" aria-hidden="true" />
              )}
              {isPending
                ? t("exports:restore.submitting")
                : state.dry_run
                  ? t("exports:restore.dialog.submitDryRun")
                  : t("exports:restore.dialog.submit")}
            </Button>
          </div>
        </form>
      )}
    </Page>
  )
}
