import { ExternalLink, Link2, MoreHorizontal, Pencil, Unlink } from "lucide-react"
import { useId, useState } from "react"
import { useTranslation } from "react-i18next"
import { Link } from "react-router-dom"

import { Alert, AlertDescription } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardHeader } from "@/components/ui/card"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu"
import { Tooltip, TooltipContent, TooltipProvider, TooltipTrigger } from "@/components/ui/tooltip"
import { commodityHref } from "@/features/commodities/listContext"
import type { DocumentReference, LinkedItemSummary } from "@/features/document-references/api"
import {
  useDocumentReferences,
  useLinkDocumentReference,
  useRemoveDocumentReference,
  useRenameDocumentReference,
} from "@/features/document-references/hooks"
import { documentAddress } from "@/features/document-references/schemas"
import { useAppToast } from "@/hooks/useAppToast"
import { parseServerError } from "@/lib/server-error"

import { DocumentReferenceDialog } from "./DocumentReferenceDialog"

interface LinkedDocumentsProps {
  commodityId: string
  slug: string
  canEdit: boolean
}

type ActiveDialog = { kind: "link" } | { kind: "rename" | "remove"; reference: DocumentReference }

export function LinkedDocuments({ commodityId, slug, canEdit }: LinkedDocumentsProps) {
  const { t } = useTranslation()
  const titleId = useId()
  const { data, isError, isFetching, refetch } = useDocumentReferences(slug, [commodityId])
  const link = useLinkDocumentReference(slug, commodityId)
  const rename = useRenameDocumentReference(slug)
  const remove = useRemoveDocumentReference(slug, commodityId)
  const [dialog, setDialog] = useState<ActiveDialog | null>(null)
  const toast = useAppToast()
  const close = () => setDialog(null)
  const references = data?.references ?? []

  if (!canEdit && !isError && references.length === 0) return null

  async function removeLink(reference: DocumentReference) {
    try {
      await remove.mutateAsync(reference.id)
      close()
    } catch (error) {
      toast.error(parseServerError(error, t("files:linkedDocuments.removeError")))
    }
  }

  return (
    <Card role="region" aria-labelledby={titleId} className="gap-4" data-testid="linked-documents">
      <CardHeader className="flex flex-wrap items-center justify-between gap-2">
        <h3 id={titleId} className="font-semibold">
          {t("files:linkedDocuments.heading")}
        </h3>
        {canEdit && (
          <Button
            type="button"
            variant="outline"
            size="sm"
            onClick={() => setDialog({ kind: "link" })}
          >
            <Link2 aria-hidden="true" />
            {t("files:linkedDocuments.add")}
          </Button>
        )}
      </CardHeader>
      <CardContent>
        {isError ? (
          <Alert variant="destructive">
            <AlertDescription className="flex flex-wrap items-center gap-2">
              {t("files:linkedDocuments.loadError")}
              <Button
                type="button"
                variant="outline"
                size="sm"
                disabled={isFetching}
                onClick={() => void refetch()}
              >
                {t("common:serverError.retry")}
              </Button>
            </AlertDescription>
          </Alert>
        ) : isFetching && !data ? (
          <p className="text-sm text-muted-foreground" aria-busy="true">
            {t("files:linkedDocuments.loading")}
          </p>
        ) : references.length === 0 ? (
          <p className="text-sm text-muted-foreground">{t("files:linkedDocuments.empty")}</p>
        ) : (
          <TooltipProvider delayDuration={200}>
            <ul className="divide-y">
              {references.map((reference) => (
                <DocumentReferenceRow
                  key={reference.id}
                  reference={reference}
                  commodityId={commodityId}
                  slug={slug}
                  linkedItems={data?.linkedItems ?? {}}
                  onAction={canEdit ? setDialog : undefined}
                />
              ))}
            </ul>
          </TooltipProvider>
        )}
      </CardContent>
      {canEdit && dialog?.kind === "link" && (
        <DocumentReferenceDialog
          slug={slug}
          busy={link.isPending}
          onClose={close}
          onSave={link.mutateAsync}
        />
      )}
      {canEdit && dialog?.kind === "rename" && (
        <DocumentReferenceDialog
          slug={slug}
          reference={dialog.reference}
          busy={rename.isPending}
          onClose={close}
          onSave={({ title }) => rename.mutateAsync({ id: dialog.reference.id, title })}
        />
      )}
      {canEdit && dialog?.kind === "remove" && (
        <Dialog open onOpenChange={(open) => !open && !remove.isPending && close()}>
          <DialogContent>
            <DialogHeader>
              <DialogTitle>{t("files:linkedDocuments.removeTitle")}</DialogTitle>
              <DialogDescription>
                {t(
                  (dialog.reference.commodity_ids?.length ?? 0) > 1
                    ? "files:linkedDocuments.removeDescription"
                    : "files:linkedDocuments.removeLastDescription"
                )}
              </DialogDescription>
            </DialogHeader>
            <DialogFooter>
              <Button type="button" variant="outline" disabled={remove.isPending} onClick={close}>
                {t("common:actions.cancel")}
              </Button>
              <Button
                type="button"
                variant="destructive"
                disabled={remove.isPending}
                onClick={() => void removeLink(dialog.reference)}
              >
                {t("files:linkedDocuments.remove")}
              </Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>
      )}
    </Card>
  )
}

interface DocumentReferenceRowProps {
  reference: DocumentReference
  commodityId: string
  slug: string
  linkedItems: Record<string, LinkedItemSummary>
  onAction?: (dialog: ActiveDialog) => void
}

function DocumentReferenceRow({
  reference,
  commodityId,
  slug,
  linkedItems,
  onAction,
}: DocumentReferenceRowProps) {
  const { t } = useTranslation()
  const url = documentAddress(reference.url ?? "")
  const source = reference.source_name || url?.host
  const related = (reference.commodity_ids ?? []).flatMap((id) => {
    const item = linkedItems[id]
    return id !== commodityId && item ? [{ id, ...item }] : []
  })

  return (
    <li
      className="flex items-start gap-3 py-3 first:pt-0 last:pb-0"
      data-testid="linked-document-row"
    >
      <span className="flex size-8 shrink-0 items-center justify-center rounded-md bg-muted">
        <Link2 className="size-4 text-muted-foreground" aria-hidden="true" />
      </span>
      <div className="min-w-0 flex-1">
        {url ? (
          <Tooltip>
            <TooltipTrigger asChild>
              <a
                href={url.href}
                target="_blank"
                rel="noreferrer noopener"
                className="inline-flex max-w-full items-center gap-1.5 text-sm font-medium hover:underline"
              >
                <span className="truncate">{reference.title}</span>
                <ExternalLink className="size-3 shrink-0" aria-hidden="true" />
                <span className="sr-only">({t("commodities:delivered.newTab")})</span>
              </a>
            </TooltipTrigger>
            <TooltipContent className="max-w-72 break-all">
              <div>{reference.title}</div>
              <div>{reference.url}</div>
            </TooltipContent>
          </Tooltip>
        ) : (
          <span className="block truncate text-sm font-medium" title={reference.title}>
            {reference.title}
          </span>
        )}
        {source && (
          <p className="truncate text-sm text-muted-foreground" title={source}>
            {source}
          </p>
        )}
        {related.length > 0 && (
          <div className="mt-1 flex flex-wrap items-baseline gap-x-2 gap-y-1 text-sm">
            <span className="text-muted-foreground">{t("files:linkedDocuments.alsoOn")}</span>
            {related.map(({ id, name, trashed }) => {
              return trashed ? (
                <span key={id} className="max-w-full truncate text-muted-foreground" title={name}>
                  {name} ({t("files:linkedDocuments.inTrash")})
                </span>
              ) : (
                <Link
                  key={id}
                  to={commodityHref(slug, id, null)}
                  className="max-w-full truncate text-primary hover:underline"
                  title={name}
                >
                  {name}
                </Link>
              )
            })}
          </div>
        )}
      </div>
      {onAction && (
        <DropdownMenu>
          <DropdownMenuTrigger asChild>
            <Button
              type="button"
              variant="ghost"
              size="icon-sm"
              aria-label={t("files:linkedDocuments.actions", { title: reference.title })}
            >
              <MoreHorizontal aria-hidden="true" />
            </Button>
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end">
            <DropdownMenuItem onSelect={() => onAction({ kind: "rename", reference })}>
              <Pencil aria-hidden="true" />
              {t("files:linkedDocuments.rename")}
            </DropdownMenuItem>
            <DropdownMenuItem
              variant="destructive"
              onSelect={() => onAction({ kind: "remove", reference })}
            >
              <Unlink aria-hidden="true" />
              {t("files:linkedDocuments.remove")}
            </DropdownMenuItem>
          </DropdownMenuContent>
        </DropdownMenu>
      )}
    </li>
  )
}
