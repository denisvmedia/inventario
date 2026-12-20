import { ClipboardCopy, KeyRound, RefreshCw, TriangleAlert } from "lucide-react"
import { useId, useState } from "react"
import { useTranslation } from "react-i18next"
import { Link } from "react-router-dom"

import { CreateAPITokenDialog } from "@/components/settings/CreateAPITokenDialog"
import { Alert, AlertDescription } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { Switch } from "@/components/ui/switch"
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table"
import { useOptionalImpersonation } from "@/features/admin/impersonation/ImpersonationContext"
import { useAPITokensList } from "@/features/api-tokens/hooks"
import { API_TOKEN_NAME_MAX } from "@/features/api-tokens/schemas"
import { useAppToast } from "@/hooks/useAppToast"
import { docsPageUrl } from "@/lib/docs-url"
import { formatRelative } from "@/lib/intl"

// Keep the Paperless fields in rendering order. Paperless can skip a field
// and the ones below it when a placeholder cannot be rendered.
const PAPERLESS_FIELDS = [
  ["title", "{{doc_title}}"],
  ["document_id", "{{doc_id}}"],
  ["source_system", "paperless-ngx"],
  ["source_instance", ""],
  ["source_name", "Paperless-ngx"],
  ["source_url", "{{doc_url}}"],
  ["seller", "{{correspondent}}"],
  ["purchase_date", "{{created}}"],
  ["asset_id", '{{ custom_fields | get_cf_value("Inventario asset ID", "") }}'],
  ["amount", '{{ custom_fields | get_cf_value("Price", "") }}'],
  ["warranty_expires_at", '{{ custom_fields | get_cf_value("Warranty until", "") }}'],
  [
    "document_type",
    '{% if document_type == "Invoice" %}invoice{% elif document_type == "Warranty" %}warranty{% elif document_type == "Manual" %}manual{% endif %}',
  ],
  ["serial_number", '{{ custom_fields | get_cf_value("Serial number", "") }}'],
  ["notes", '{{ custom_fields | get_cf_value("Inventario notes", "") }}'],
] as const

interface DocumentDeliverySetupProps {
  groupId: string
  groupName: string
  groupSlug: string
  origin?: string
}

export function DocumentDeliverySetup({
  groupId,
  groupName,
  groupSlug,
  origin = window.location.origin,
}: DocumentDeliverySetupProps) {
  const { t } = useTranslation()
  const [dialog, setDialog] = useState(false)
  const impersonating = useOptionalImpersonation()?.active ?? false
  const tokenName = Array.from(t("groups:documentDelivery.presetName", { group: groupName }))
    .slice(0, API_TOKEN_NAME_MAX)
    .join("")

  return (
    <section className="space-y-4" data-testid="group-section-document-delivery">
      <header>
        <h2 className="text-base font-semibold">{t("groups:documentDelivery.title")}</h2>
        <p className="text-sm text-muted-foreground">{t("groups:documentDelivery.description")}</p>
      </header>
      <Card>
        <CardHeader>
          <CardTitle>{t("groups:documentDelivery.tokenTitle")}</CardTitle>
          <CardDescription>
            {impersonating
              ? t("settings:apiTokens.createCard.impersonating")
              : t("groups:documentDelivery.tokenDescription")}
          </CardDescription>
        </CardHeader>
        <CardContent>
          <Button type="button" onClick={() => setDialog(true)} disabled={impersonating}>
            <KeyRound className="size-4" aria-hidden="true" />
            {t("groups:documentDelivery.createToken")}
          </Button>
          <CreateAPITokenDialog
            open={dialog && !impersonating}
            onOpenChange={setDialog}
            delivery={{
              groupId,
              groupName,
              tokenName,
            }}
          />
        </CardContent>
      </Card>
      <PaperlessWebhook groupSlug={groupSlug} origin={origin} />
      <DeliveryActivity groupId={groupId} />
    </section>
  )
}

function PaperlessWebhook({ groupSlug, origin }: { groupSlug: string; origin: string }) {
  const { t } = useTranslation()
  const id = useId()
  const [includeFile, setIncludeFile] = useState(true)
  const [instance, setInstance] = useState("")
  const name = instance.trim()
  const location = new URL(`/api/v1/g/${encodeURIComponent(groupSlug)}/intake`, origin)
  const loopback = ["localhost", "127.0.0.1", "[::1]"].includes(location.hostname)

  return (
    <Card>
      <CardHeader>
        <CardTitle>{t("groups:documentDelivery.webhookTitle")}</CardTitle>
        <CardDescription>
          {t("groups:documentDelivery.paperlessVersion")}{" "}
          <a
            className="text-primary underline-offset-4 hover:underline"
            href={docsPageUrl("documents-from-other-systems", "choose-when-and-where-to-send")}
            target="_blank"
            rel="noreferrer"
          >
            {t("groups:documentDelivery.triggersLink")}
          </a>
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-4">
        {loopback ? (
          <Alert>
            <TriangleAlert className="size-4" aria-hidden="true" />
            <AlertDescription>{t("groups:documentDelivery.loopback")}</AlertDescription>
          </Alert>
        ) : null}
        <WebhookValue label={t("groups:documentDelivery.url")} value={location.href} />
        <div className="space-y-2">
          <h3 className="text-sm font-medium">{t("groups:documentDelivery.headers")}</h3>
          <WebhookValue label={t("groups:documentDelivery.headerName")} value="Authorization" />
          <Input
            aria-label={t("groups:documentDelivery.authorizationValue")}
            value="Bearer <token>"
            readOnly
            className="font-mono md:text-xs"
          />
          <p className="text-sm text-muted-foreground">{t("groups:documentDelivery.tokenOnce")}</p>
        </div>
        <ul className="space-y-1 text-sm">
          <li>{t("groups:documentDelivery.useParameters")}</li>
          <li>{t("groups:documentDelivery.jsonOff")}</li>
        </ul>
        <div className="flex items-start gap-3">
          <Switch
            id={`${id}-include`}
            checked={includeFile}
            onCheckedChange={setIncludeFile}
            aria-describedby={`${id}-include-help`}
          />
          <div className="space-y-1">
            <Label htmlFor={`${id}-include`}>{t("groups:documentDelivery.includeDocument")}</Label>
            <p id={`${id}-include-help`} className="text-sm text-muted-foreground">
              {t(
                includeFile
                  ? "groups:documentDelivery.copyMode"
                  : "groups:documentDelivery.referenceMode"
              )}
            </p>
          </div>
        </div>
        <div className="space-y-1.5">
          <Label htmlFor={`${id}-instance`}>{t("groups:documentDelivery.sourceInstance")}</Label>
          <Input
            id={`${id}-instance`}
            value={instance}
            onChange={(event) => setInstance(event.target.value)}
            placeholder="home"
            aria-describedby={`${id}-instance-help`}
          />
          <p id={`${id}-instance-help`} className="text-sm text-muted-foreground">
            {t("groups:documentDelivery.sourceInstanceHelp")}
          </p>
        </div>
        <div className="space-y-1">
          <h3 className="text-sm font-medium">{t("groups:documentDelivery.params")}</h3>
          <p className="text-sm text-muted-foreground">{t("groups:documentDelivery.paramsHelp")}</p>
          <Table aria-label={t("groups:documentDelivery.params")}>
            <TableHeader>
              <TableRow>
                <TableHead>{t("groups:documentDelivery.headerName")}</TableHead>
                <TableHead>{t("groups:documentDelivery.paramValue")}</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {PAPERLESS_FIELDS.filter(([field]) => field !== "source_instance" || name).map(
                ([field, preset]) => {
                  const value = field === "source_instance" ? name : preset
                  return (
                    <TableRow key={field}>
                      <TableCell>
                        <div className="flex items-center gap-1">
                          <code className="text-xs">{field}</code>
                          <CopyValue label={field} value={field} />
                        </div>
                      </TableCell>
                      <TableCell className="whitespace-normal">
                        <div className="flex items-center justify-between gap-2">
                          <code className="break-all text-xs">{value}</code>
                          <CopyValue
                            label={`${field} · ${t("groups:documentDelivery.paramValue")}`}
                            value={value}
                          />
                        </div>
                      </TableCell>
                    </TableRow>
                  )
                }
              )}
            </TableBody>
          </Table>
        </div>
      </CardContent>
    </Card>
  )
}

function WebhookValue({ label, value }: { label: string; value: string }) {
  const id = useId()
  return (
    <div className="space-y-1.5">
      <Label htmlFor={id}>{label}</Label>
      <div className="flex items-center gap-2">
        <Input
          id={id}
          value={value}
          onFocus={(event) => event.currentTarget.select()}
          readOnly
          className="font-mono md:text-xs"
        />
        <CopyValue label={label} value={value} />
      </div>
    </div>
  )
}

function CopyValue({ label, value }: { label: string; value: string }) {
  const { t } = useTranslation()
  const toast = useAppToast()
  async function copy() {
    try {
      await navigator.clipboard.writeText(value)
      toast.success(t("settings:apiTokens.reveal.copied"))
    } catch {
      toast.error(t("settings:apiTokens.reveal.copyFailed"))
    }
  }
  return (
    <Button
      type="button"
      variant="ghost"
      size="icon"
      className="shrink-0"
      aria-label={t("groups:documentDelivery.copy", { label })}
      onClick={() => void copy()}
    >
      <ClipboardCopy className="size-4" aria-hidden="true" />
    </Button>
  )
}

function DeliveryActivity({ groupId }: { groupId: string }) {
  const { t } = useTranslation()
  const query = useAPITokensList()
  const tokens = (query.data?.tokens ?? []).filter(
    (token) => token.scope === "intake" && token.group_id === groupId
  )
  return (
    <Card>
      <CardHeader>
        <CardTitle>{t("groups:documentDelivery.activity")}</CardTitle>
        <CardDescription>
          <Link
            className="text-primary underline-offset-4 hover:underline"
            to="/profile/api-tokens"
          >
            {t("groups:documentDelivery.manageTokens")}
          </Link>
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-3">
        {tokens.length > 0 ? (
          <ul className="divide-y divide-border">
            {tokens.map((token) => (
              <li key={token.id} className="flex flex-wrap justify-between gap-x-3 py-2 text-sm">
                <span className="font-medium">{token.name}</span>
                <span className="text-muted-foreground">
                  {token.last_used_at
                    ? t("settings:apiTokens.card.lastUsed", {
                        value: formatRelative(token.last_used_at),
                      })
                    : t("settings:apiTokens.card.neverUsed")}
                </span>
              </li>
            ))}
          </ul>
        ) : (
          <p className="text-sm text-muted-foreground" role="status">
            {t(
              query.isPending
                ? "groups:documentDelivery.loading"
                : query.isError
                  ? "groups:documentDelivery.loadError"
                  : "groups:documentDelivery.noTokens"
            )}
          </p>
        )}
        <Button
          type="button"
          size="sm"
          variant="outline"
          disabled={query.isFetching}
          onClick={() => void query.refetch()}
        >
          <RefreshCw className="size-4" aria-hidden="true" />
          {t("groups:documentDelivery.refresh")}
        </Button>
      </CardContent>
    </Card>
  )
}
