import { Sparkles, TriangleAlert } from "lucide-react"
import { useId } from "react"
import { useTranslation } from "react-i18next"

import { AIVisionSettingsForm } from "@/components/ai-vision/AIVisionSettingsForm"
import { Alert, AlertTitle } from "@/components/ui/alert"
import { Card, CardContent } from "@/components/ui/card"
import { Label } from "@/components/ui/label"
import { Switch } from "@/components/ui/switch"
import type { GroupAIVision } from "@/features/group/api"
import {
  useDeliveredDocumentScan,
  useGroupAIVision,
  useListGroupAIModels,
  useSaveGroupAIVision,
  useSaveDeliveredDocumentScan,
  useTestGroupAIProvider,
} from "@/features/group/hooks"

// GroupAISection lets a group admin give the group its own AI scan
// providers, or turn AI scanning off in the group (#3169). They replace the
// organization's setting for scans in the group, while the organization
// allows it.
export function GroupAISection({
  groupId,
  groupSlug,
}: {
  groupId: string
  groupSlug: string | null
}) {
  const { t } = useTranslation("admin")
  const query = useGroupAIVision(groupId)
  const save = useSaveGroupAIVision(groupId, groupSlug)
  const test = useTestGroupAIProvider(groupId)
  const listModels = useListGroupAIModels(groupId)

  let body
  if (query.isError && !query.data) {
    body = (
      <div className="rounded-xl border border-destructive/30 bg-destructive/5 p-6 text-sm text-destructive">
        {t("aiVision.loadError")}
      </div>
    )
  } else if (query.isLoading || !query.data) {
    body = (
      <div className="rounded-xl border border-border bg-card p-6 text-sm text-muted-foreground">
        {t("aiVision.loading")}
      </div>
    )
  } else {
    const data = query.data
    body = (
      <AIVisionSettingsForm
        // A draft belongs to its group: another group starts a fresh form.
        key={groupId}
        data={data}
        editable
        summary={<GroupSourceSummary data={data} />}
        blocked={
          data.allowed ? undefined : (
            <p className="text-sm text-muted-foreground" data-testid="ai-vision-group-not-allowed">
              {t("aiVision.group.notAllowed.detail")}
            </p>
          )
        }
        modeKeyPrefix="aiVision.groupMode"
        save={save}
        test={test}
        listModels={listModels}
        refetchFailed={query.isError}
        onRetry={() => void query.refetch()}
        testId="group-ai-vision"
      />
    )
  }
  return (
    <section data-testid="group-section-ai">
      <h2 className="mb-1 text-base font-semibold">{t("aiVision.group.title")}</h2>
      <p className="mb-4 text-sm text-muted-foreground">{t("aiVision.group.subtitle")}</p>
      {body}
      <DeliveredDocumentScanSwitch key={groupId} groupId={groupId} />
    </section>
  )
}

function DeliveredDocumentScanSwitch({ groupId }: { groupId: string }) {
  const { t } = useTranslation("admin")
  const id = useId()
  const query = useDeliveredDocumentScan(groupId)
  const save = useSaveDeliveredDocumentScan(groupId)
  if (!query.data?.available) return null

  return (
    <Card className="mt-4">
      <CardContent>
        <div className="flex items-start justify-between gap-4">
          <div className="space-y-1">
            <Label htmlFor={id}>{t("aiVision.group.deliveredDocuments.label")}</Label>
            <p id={`${id}-hint`} className="text-sm text-muted-foreground">
              {t("aiVision.group.deliveredDocuments.hint")}
            </p>
          </div>
          <Switch
            id={id}
            aria-describedby={`${id}-hint`}
            checked={query.data.enabled ?? false}
            disabled={save.isPending}
            onCheckedChange={(enabled) => save.mutate(enabled)}
          />
        </div>
        {save.isError ? (
          <p role="alert" className="mt-3 text-sm text-destructive">
            {t("aiVision.group.deliveredDocuments.error")}
          </p>
        ) : null}
      </CardContent>
    </Card>
  )
}

// GroupSourceSummary says what a scan in the group uses now.
function GroupSourceSummary({ data }: { data: GroupAIVision }) {
  const { t } = useTranslation("admin")
  if (data.source === "group") {
    return (
      <Alert data-testid="ai-vision-source-group">
        <Sparkles className="size-4" />
        <AlertTitle>
          {t("aiVision.group.source.group", { count: data.providers.length })}
        </AlertTitle>
      </Alert>
    )
  }
  if (data.source === "group_off") {
    return (
      <Alert data-testid="ai-vision-source-group-off">
        <TriangleAlert className="size-4" />
        <AlertTitle>{t("aiVision.group.source.groupOff")}</AlertTitle>
      </Alert>
    )
  }
  if (data.allowed && data.mode === "custom" && data.source === "none") {
    return (
      <Alert variant="destructive" data-testid="ai-vision-source-group-none">
        <TriangleAlert className="size-4" />
        <AlertTitle>{t("aiVision.group.source.groupNone")}</AlertTitle>
      </Alert>
    )
  }
  // The organization's setting applies: inherit mode, or the organization
  // does not let groups set their own.
  // group and group_off were answered above, so the source is one the
  // organization's setting gives.
  const inherited = data.source as GroupAIVision["inherited_source"]
  const unavailable = inherited === "none" || inherited === "off"
  return (
    <Alert
      variant={inherited === "none" ? "destructive" : "default"}
      data-testid={`ai-vision-source-inherited-${inherited}`}
    >
      {unavailable ? <TriangleAlert className="size-4" /> : <Sparkles className="size-4" />}
      <AlertTitle>{t(`aiVision.group.source.inherited.${inherited}`)}</AlertTitle>
    </Alert>
  )
}
