import { Sparkles, TriangleAlert } from "lucide-react"
import { useTranslation } from "react-i18next"

import { AIVisionSettingsForm } from "@/components/ai-vision/AIVisionSettingsForm"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { type TenantAIVision } from "@/features/admin/api"
import {
  useAdminTenantAIVision,
  useSaveAdminTenantAIVision,
  useListAdminTenantAIModels,
  useTestAdminTenantAIProvider,
} from "@/features/admin/hooks"

interface TenantAIVisionTabProps {
  tenantId: string
  canManage: boolean
}

// TenantAIVisionTab shows and edits a tenant's own AI scan providers
// (#3169). A tenant with providers uses them, in the listed order, falling
// back to the next one when a provider fails; without them it uses the
// server's provider; with neither, AI scanning is off for the tenant. The
// platform admin also decides here whether the tenant's groups may set
// their own providers.
export function TenantAIVisionTab({ tenantId, canManage }: TenantAIVisionTabProps) {
  const { t } = useTranslation("admin")
  const query = useAdminTenantAIVision(tenantId)
  const save = useSaveAdminTenantAIVision(tenantId)
  const test = useTestAdminTenantAIProvider(tenantId)
  const listModels = useListAdminTenantAIModels(tenantId)

  // A failed refetch keeps the form, and any edits in it, on screen.
  if (query.isError && !query.data) {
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
  const data = query.data
  return (
    <AIVisionSettingsForm
      // A draft belongs to its tenant: another tenant starts a fresh form.
      key={tenantId}
      data={data}
      editable={canManage}
      summary={<SourceSummary data={data} />}
      blocked={
        data.tenant_providers_allowed ? undefined : (
          <p className="text-sm text-muted-foreground" data-testid="ai-vision-tenant-providers-off">
            {t("aiVision.tenantProvidersOff")}
          </p>
        )
      }
      modeKeyPrefix="aiVision.mode"
      groupsAllowed={data.groups_allowed ?? false}
      save={save}
      test={test}
      listModels={listModels}
      refetchFailed={query.isError}
      onRetry={() => void query.refetch()}
      testId="admin-tenant-ai-vision"
    />
  )
}

// SourceSummary says which providers a scan of this tenant uses now.
function SourceSummary({ data }: { data: TenantAIVision }) {
  const { t } = useTranslation("admin")
  if (data.source === "off") {
    return (
      <Alert data-testid="ai-vision-source-off">
        <TriangleAlert className="size-4" />
        <AlertTitle>{t("aiVision.source.off.title")}</AlertTitle>
        <AlertDescription>{t("aiVision.source.off.detail")}</AlertDescription>
      </Alert>
    )
  }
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
