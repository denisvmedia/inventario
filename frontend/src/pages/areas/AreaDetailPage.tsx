import { useEffect, useState } from "react"
import { Link, useMatch, useNavigate, useParams } from "react-router-dom"
import { useTranslation } from "react-i18next"
import { ChevronDown, Package, Pencil, QrCode, Trash2 } from "lucide-react"

import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu"
import { Page } from "@/components/ui/page"
import { Skeleton } from "@/components/ui/skeleton"
import { DropOverlay } from "@/components/files/DropOverlay"
import { EntityFilesPanel } from "@/components/files/EntityFilesPanel"
import { UploadFilesDialog } from "@/components/files/UploadFilesDialog"
import { useFileDropZone } from "@/components/files/useFileDropZone"
import { LocationsBreadcrumb } from "@/components/locations/LocationsBreadcrumb"
import { AreaFormDialog } from "@/components/locations/AreaFormDialog"
import { DeleteWithItemsDialog } from "@/components/locations/DeleteWithItemsDialog"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { AreaItemsPanel } from "@/pages/areas/AreaItemsPanel"
import { useArea, useDeleteArea, useUpdateArea } from "@/features/areas/hooks"
import { useContainerItemCounter, type ContainerItemCount } from "@/features/commodities/hooks"
import { useLocation, useLocations } from "@/features/locations/hooks"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useGroupPermissions } from "@/features/group/roles"
import { labelsPageHref } from "@/features/labels/links"
import { useAppToast } from "@/hooks/useAppToast"
import { toastMutationError } from "@/lib/mutation-error-toast"
import { useConfirm } from "@/hooks/useConfirm"
import type { DeleteStrategy } from "@/features/areas/api"

interface AreaDetailPageProps {
  initialMode?: "edit"
}

// /areas/:id — single-area detail. Header + edit/delete actions plus an
// inline items panel modelled on `design-mocks/src/views/LocationPickerView.tsx`
// Level 3 (stats strip + full toolbar / filters / sort / view-mode /
// pagination, scoped to the area), and an Area Files panel beneath. The
// drop overlay catches files dragged over the page and routes them
// through the unified `UploadFilesDialog` with `linkedEntityType="area"`
// — mirrors the LocationDetailPage shape (#1448).
export function AreaDetailPage({ initialMode }: AreaDetailPageProps = {}) {
  const { t } = useTranslation()
  const params = useParams<{ id: string }>()
  const id = params.id ?? ""
  const navigate = useNavigate()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug

  const area = useArea(id, { enabled: !!currentGroup })
  // Fetch the parent location for the breadcrumb. The detail endpoint
  // doesn't include the parent's name, so we hit /locations/:id once
  // the area resolves.
  const parent = useLocation(area.data?.location_id, {
    enabled: !!area.data?.location_id,
  })
  const allLocations = useLocations({ enabled: !!currentGroup })
  // Counts the area's items when a delete starts, to pick the prompt.
  const countItems = useContainerItemCounter()
  // Editing the area needs admin or owner; attaching files needs the user
  // role. Other members get the page without the actions the server would
  // refuse.
  const { canEditContent, canManageLocations } = useGroupPermissions()
  const updateArea = useUpdateArea(id)
  const deleteArea = useDeleteArea()

  const toast = useAppToast()
  const confirm = useConfirm()

  const [editOpen, setEditOpen] = useState(initialMode === "edit")
  // Open state and item counts of the non-empty (strategy-choice) delete
  // dialog (#2137). The counts outlive the open state, so the copy does not
  // change while the dialog closes.
  const [deleteWithItemsOpen, setDeleteWithItemsOpen] = useState(false)
  const [deleteItems, setDeleteItems] = useState<ContainerItemCount>({ total: 0, inactive: 0 })

  // Drop-overlay + upload dialog wiring — same pattern as
  // LocationDetailPage. Dragging files anywhere on the page surfaces the
  // overlay; releasing seeds the dialog with the drop's files and the
  // area's id/name so the unified UploadFilesDialog links them on
  // success.
  const [uploadOpen, setUploadOpen] = useState(false)
  const [pendingDropFiles, setPendingDropFiles] = useState<File[]>([])
  const dropZone = useFileDropZone({
    onFiles: (files) => {
      setPendingDropFiles(files)
      setUploadOpen(true)
    },
    disabled: uploadOpen || !canEditContent,
  })

  const editMatch = useMatch({ path: "/g/:groupSlug/areas/:id/edit", end: true })
  useEffect(() => {
    // Deep-link sync from URL → local dialog state.
    // eslint-disable-next-line react-hooks/set-state-in-effect
    if (editMatch && !editOpen) setEditOpen(true)
  }, [editMatch, editOpen])

  function closeDialog() {
    setEditOpen(false)
    if (editMatch && slug && id) {
      navigate(`/g/${encodeURIComponent(slug)}/areas/${encodeURIComponent(id)}`, {
        replace: true,
      })
    }
  }

  async function handleEdit(values: { name: string; location_id: string; icon: string }) {
    await updateArea.mutateAsync(values)
    toast.success(t("locations:toast.areaUpdated"))
  }

  function navigateAfterDelete() {
    if (slug && area.data?.location_id) {
      navigate(
        `/g/${encodeURIComponent(slug)}/locations/${encodeURIComponent(area.data.location_id)}`,
        { replace: true }
      )
    } else if (slug) {
      navigate(`/g/${encodeURIComponent(slug)}/locations`, { replace: true })
    }
  }

  // Shared delete path. `strategy` is omitted for an empty area (the BE's
  // safe default) and supplied when the user picks one in the non-empty
  // dialog (#2137).
  async function runDelete(strategy?: DeleteStrategy) {
    if (!id) return
    try {
      await deleteArea.mutateAsync({ id, strategy })
      toast.success(t("locations:toast.areaDeleted"))
      navigateAfterDelete()
    } catch (err) {
      toastMutationError(err, t("locations:toast.areaDeleteError"))
    }
  }

  async function handleDelete() {
    if (!id) return
    // Non-empty → offer the cascade/unlink choice; empty → plain confirm.
    // The count is the server's, inactive items included, as the delete
    // acts on them too. If the lookup fails, the plain confirm stands in:
    // the server refuses a plain delete of an area that holds items.
    let items: ContainerItemCount = { total: 0, inactive: 0 }
    try {
      items = await countItems({ areaId: id })
    } catch {
      // Fall through to the plain confirm.
    }
    if (items.total > 0) {
      setDeleteItems(items)
      setDeleteWithItemsOpen(true)
      return
    }
    const ok = await confirm({
      title: t("locations:delete.areaTitle", { name: area.data?.name ?? "" }),
      description: t("locations:delete.areaDescription"),
      confirmLabel: t("common:actions.delete"),
      destructive: true,
    })
    if (!ok) return
    await runDelete()
  }

  if (area.isError) {
    return (
      <Page width="wide">
        <RouteTitle title={t("locations:areaDetail.errorTitle")} />
        <Alert variant="destructive" data-testid="area-detail-error">
          <AlertTitle>{t("locations:areaDetail.errorTitle")}</AlertTitle>
          <AlertDescription>{t("locations:areaDetail.errorDescription")}</AlertDescription>
        </Alert>
      </Page>
    )
  }

  const locationsHref = slug ? `/g/${encodeURIComponent(slug)}/locations` : "#"
  const parentHref =
    slug && area.data?.location_id
      ? `/g/${encodeURIComponent(slug)}/locations/${encodeURIComponent(area.data.location_id)}`
      : undefined
  // The breadcrumb's back chevron mirrors the most-natural "one level
  // up" target: parent location when known, locations list otherwise.
  const breadcrumbBackHref = parentHref ?? locationsHref

  return (
    <>
      <RouteTitle title={area.data?.name ?? t("locations:areaDetail.fallbackTitle")} />
      <Page
        width="wide"
        className="relative min-w-0 max-sm:px-0"
        data-testid="page-area-detail"
        {...dropZone.bindProps}
      >
        {dropZone.isDragging ? (
          <DropOverlay
            label={t("files:entityPanel.dropOverlay_area")}
            hint={t("files:entityPanel.dropHint")}
          />
        ) : null}
        <LocationsBreadcrumb
          backHref={breadcrumbBackHref}
          backLabel={t("locations:areaDetail.back")}
          navLabel={t("locations:breadcrumb.navLabel")}
          segments={[
            {
              label: t("locations:breadcrumb.locations"),
              to: locationsHref,
              testId: "breadcrumb-locations",
            },
            {
              label: parent.data?.name ?? t("locations:detail.fallbackTitle"),
              to: parentHref,
              testId: "breadcrumb-location",
            },
            {
              label: area.data?.name ?? t("locations:areaDetail.fallbackTitle"),
              testId: "breadcrumb-current",
            },
          ]}
          testId="area-detail-breadcrumb"
        />

        {area.isLoading ? (
          <div className="space-y-3" data-testid="area-detail-loading">
            <Skeleton className="h-8 w-64" />
            <Skeleton className="h-4 w-full max-w-96" />
          </div>
        ) : area.data ? (
          <header className="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between">
            <div className="min-w-0">
              <h1 className="flex items-center gap-2 text-2xl font-semibold tracking-tight">
                {area.data.icon ? (
                  <span
                    className="text-2xl leading-none"
                    aria-hidden="true"
                    data-testid="area-detail-icon"
                  >
                    {area.data.icon}
                  </span>
                ) : (
                  <Package className="size-5 text-muted-foreground" aria-hidden="true" />
                )}
                <span className="truncate">{area.data.name}</span>
              </h1>
            </div>
            <div className="flex max-w-full flex-wrap items-center gap-2">
              {/* Print labels (#2807): the box label, or the box plus one
                  label per item in it. Not in the mock; see
                  design-deviations. */}
              {slug ? (
                <DropdownMenu>
                  <DropdownMenuTrigger asChild>
                    <Button
                      type="button"
                      variant="outline"
                      className="gap-2"
                      data-testid="area-detail-print-labels"
                    >
                      <QrCode className="size-4" aria-hidden="true" />
                      {t("locations:areaDetail.printLabels")}
                      <ChevronDown className="size-4 opacity-60" aria-hidden="true" />
                    </Button>
                  </DropdownMenuTrigger>
                  <DropdownMenuContent align="end">
                    <DropdownMenuItem asChild>
                      <Link
                        to={labelsPageHref(slug, { areas: [id] })}
                        data-testid="area-detail-print-area-label"
                      >
                        {t("locations:areaDetail.printAreaLabel")}
                      </Link>
                    </DropdownMenuItem>
                    <DropdownMenuItem asChild>
                      <Link
                        to={labelsPageHref(slug, { areas: [id], areaItems: id })}
                        data-testid="area-detail-print-item-labels"
                      >
                        {t("locations:areaDetail.printAreaAndItemLabels")}
                      </Link>
                    </DropdownMenuItem>
                  </DropdownMenuContent>
                </DropdownMenu>
              ) : null}
              {canManageLocations ? (
                <>
                  <Button
                    type="button"
                    variant="outline"
                    onClick={() => setEditOpen(true)}
                    data-testid="area-detail-edit"
                    className="gap-2"
                  >
                    <Pencil className="size-4" aria-hidden="true" />
                    {t("locations:detail.edit")}
                  </Button>
                  <Button
                    type="button"
                    variant="outline"
                    onClick={handleDelete}
                    data-testid="area-detail-delete"
                    className="gap-2 text-destructive hover:bg-destructive/10 hover:text-destructive dark:hover:text-destructive"
                  >
                    <Trash2 className="size-4" aria-hidden="true" />
                    {t("common:actions.delete")}
                  </Button>
                </>
              ) : null}
            </div>
          </header>
        ) : null}

        {area.data ? (
          <>
            <AreaItemsPanel areaId={id} />
            <EntityFilesPanel
              linkedEntityType="area"
              linkedEntityId={id}
              entityName={area.data?.name}
              canEdit={canEditContent}
              onAttachClick={
                canEditContent
                  ? () => {
                      setPendingDropFiles([])
                      setUploadOpen(true)
                    }
                  : undefined
              }
            />
          </>
        ) : null}
      </Page>

      <AreaFormDialog
        open={canManageLocations && editOpen}
        onOpenChange={(open) => (open ? null : closeDialog())}
        area={area.data}
        locations={allLocations.data ?? []}
        onSubmit={handleEdit}
        isPending={updateArea.isPending}
      />

      <DeleteWithItemsDialog
        open={canManageLocations && deleteWithItemsOpen}
        kind="area"
        name={area.data?.name ?? ""}
        itemCount={deleteItems.total}
        inactiveCount={deleteItems.inactive}
        isPending={deleteArea.isPending}
        onResolve={(strategy) => {
          setDeleteWithItemsOpen(false)
          if (strategy) void runDelete(strategy)
        }}
      />

      <UploadFilesDialog
        open={canEditContent && uploadOpen}
        onOpenChange={(open) => {
          setUploadOpen(open)
          if (!open) setPendingDropFiles([])
        }}
        linkedEntity={{
          type: "area",
          id,
          name: area.data?.name,
        }}
        initialFiles={pendingDropFiles}
      />
    </>
  )
}
