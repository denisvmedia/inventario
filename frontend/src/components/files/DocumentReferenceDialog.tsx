import { zodResolver } from "@hookform/resolvers/zod"
import { TriangleAlert } from "lucide-react"
import { useEffect, useId, useState } from "react"
import { useForm, useWatch } from "react-hook-form"
import { useTranslation } from "react-i18next"

import { FieldError } from "@/components/FieldError"
import { Alert, AlertDescription } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import {
  previewDocumentReference,
  type DocumentReference,
  type DocumentReferencePreview,
} from "@/features/document-references/api"
import {
  documentAddress,
  linkDocumentSchema,
  renameDocumentSchema,
  type LinkDocumentInput,
} from "@/features/document-references/schemas"
import { useDebouncedValue } from "@/hooks/useDebouncedValue"
import { parseServerError } from "@/lib/server-error"

interface DocumentReferenceDialogProps {
  slug: string
  reference?: DocumentReference
  busy: boolean
  onClose: () => void
  onSave: (values: LinkDocumentInput) => Promise<unknown>
}

export function DocumentReferenceDialog({
  slug,
  reference,
  busy,
  onClose,
  onSave,
}: DocumentReferenceDialogProps) {
  const { t } = useTranslation()
  const id = useId()
  const [serverError, setServerError] = useState("")
  const form = useForm<LinkDocumentInput>({
    resolver: zodResolver(reference ? renameDocumentSchema : linkDocumentSchema),
    defaultValues: { url: "", title: reference?.title ?? "" },
  })
  const { errors } = form.formState
  const url = useWatch({ control: form.control, name: "url" }).trim()
  const preview = useReferencePreview(slug, url)
  const share = /(?:^|\/)share\/[^/]/.test(documentAddress(url)?.pathname ?? "")

  async function submit(values: LinkDocumentInput) {
    setServerError("")
    try {
      await onSave(values)
      onClose()
    } catch (error) {
      setServerError(parseServerError(error, t("files:linkedDocuments.saveError")))
    }
  }

  return (
    <Dialog open onOpenChange={(open) => !open && !busy && onClose()}>
      <DialogContent variant="fullscreen-mobile" className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>
            {t(reference ? "files:linkedDocuments.renameTitle" : "files:linkedDocuments.add")}
          </DialogTitle>
          <DialogDescription>
            {t(
              reference
                ? "files:linkedDocuments.renameDescription"
                : "files:linkedDocuments.addDescription"
            )}
          </DialogDescription>
        </DialogHeader>
        <form className="space-y-4" onSubmit={form.handleSubmit(submit)} noValidate>
          {!reference && (
            <div className="space-y-1.5">
              <Label htmlFor={`${id}-url`}>{t("files:linkedDocuments.url")}</Label>
              <Input
                id={`${id}-url`}
                type="url"
                autoComplete="off"
                disabled={busy}
                aria-required
                aria-invalid={!!errors.url}
                aria-describedby={errors.url ? `${id}-url-error` : undefined}
                {...form.register("url")}
              />
              <FieldError id={`${id}-url-error`} message={errors.url?.message} />
              {share && (
                <Alert>
                  <TriangleAlert className="size-4" aria-hidden="true" />
                  <AlertDescription>{t("files:linkedDocuments.shareWarning")}</AlertDescription>
                </Alert>
              )}
              {preview && (preview.source_name || preview.linked_items) ? (
                <p className="text-sm text-muted-foreground" aria-live="polite">
                  {preview.linked_items
                    ? t("files:linkedDocuments.existing", {
                        count: preview.linked_items,
                        title: preview.title,
                      })
                    : preview.title}
                </p>
              ) : null}
            </div>
          )}
          <div className="space-y-1.5">
            <Label htmlFor={`${id}-title`}>
              {t(
                reference
                  ? "files:linkedDocuments.titleLabel"
                  : "files:linkedDocuments.optionalTitle"
              )}
            </Label>
            <Input
              id={`${id}-title`}
              autoComplete="off"
              disabled={busy}
              placeholder={preview?.title}
              aria-invalid={!!errors.title}
              aria-describedby={errors.title ? `${id}-title-error` : undefined}
              {...form.register("title")}
            />
            <FieldError id={`${id}-title-error`} message={errors.title?.message} />
          </div>
          {serverError && (
            <p role="alert" className="text-sm text-destructive">
              {serverError}
            </p>
          )}
          <DialogFooter>
            <Button type="button" variant="outline" disabled={busy} onClick={onClose}>
              {t("common:actions.cancel")}
            </Button>
            <Button type="submit" disabled={busy}>
              {t(reference ? "common:actions.save" : "files:linkedDocuments.add")}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}

function useReferencePreview(slug: string, url: string) {
  const delayed = useDebouncedValue(url)
  const [preview, setPreview] = useState<{
    slug: string
    url: string
    data?: DocumentReferencePreview
  }>()
  useEffect(() => {
    if (!linkDocumentSchema.shape.url.safeParse(delayed).success) return
    const request = new AbortController()
    void previewDocumentReference(slug, delayed, request.signal).then(
      (data) => {
        if (!request.signal.aborted) setPreview({ slug, url: delayed, data })
      },
      () => {
        if (!request.signal.aborted) setPreview({ slug, url: delayed })
      }
    )
    return () => request.abort()
  }, [delayed, slug])
  return preview?.slug === slug && preview.url === url ? preview.data : undefined
}
