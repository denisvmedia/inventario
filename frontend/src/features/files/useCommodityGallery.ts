import { useEffect, useMemo } from "react"
import { useInfiniteQuery } from "@tanstack/react-query"

import type { CommodityCover } from "@/features/commodities/api"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useHoldItem } from "@/hooks/useItemHold"
import { listFiles } from "./api"
import { galleryImage, galleryImages, type GalleryImage } from "./gallery"
import { useFile } from "./hooks"
import { fileKeys } from "./keys"

const PAGE_SIZE = 48

// The first page carries the cover count. Only page through the rest of the
// metadata while the viewer is open. The strip lazy-loads actual thumbnails.
export function useCommodityGallery(id: string, open: boolean, count = false) {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const { data, isFetching, isError, hasNextPage, fetchNextPage, refetch } = useInfiniteQuery({
    queryKey: [...fileKeys.group(slug), "gallery", id],
    enabled: !!id && (open || count),
    initialPageParam: 1,
    queryFn: ({ pageParam, signal }) =>
      listFiles({
        linkedEntityType: "commodity",
        linkedEntityId: id,
        category: "images",
        type: "image",
        page: pageParam,
        perPage: PAGE_SIZE,
        signal,
      }),
    getNextPageParam: (last, pages) =>
      last.files.length && pages.length * PAGE_SIZE < last.total ? pages.length + 1 : undefined,
  })
  useEffect(() => {
    if (open && hasNextPage && !isFetching && !isError) void fetchNextPage()
  }, [open, hasNextPage, isFetching, isError, fetchNextPage])

  const photos = useMemo(() => {
    const rows = data?.pages.flatMap((page) => page.files) ?? []
    return Array.from(new Map(galleryImages(rows).map((photo) => [photo.id, photo])).values())
  }, [data])
  return {
    photos,
    total: data?.pages[0]?.total ?? 0,
    loading: isFetching || (hasNextPage && !isError),
    retry: isError ? () => void (hasNextPage ? fetchNextPage() : refetch()) : undefined,
  }
}

// A cover without any thumbnail URL has nothing to draw.
export function coverHasImage(cover: CommodityCover | undefined): cover is CommodityCover {
  return !!cover?.fileId && Object.values(cover.thumbnails ?? {}).some(Boolean)
}

export interface CoverGalleryOptions {
  // The viewer is open: page through every photo.
  open: boolean
  // Put the cover first, as Quick view draws it above the other photos.
  // Otherwise the cover keeps its place among them and leads only while the
  // loaded pages do not hold it.
  coverFirst?: boolean
}

// The item's photos for the viewer, the cover among them. An older pinned
// cover may lie beyond the loaded pages: until it shows up there, the viewer
// takes it from its own file record, read only while the viewer is open.
// Never open a thumbnail URL as the original. While the viewer is open it
// holds the item page on this item, so a finished Mark as reviewed does not
// move on under it.
export function useCoverGallery(
  id: string,
  cover: CommodityCover | undefined,
  name: string,
  { open, coverFirst = false }: CoverGalleryOptions
) {
  const { photos, total, loading, retry } = useCommodityGallery(id, open, true)
  useHoldItem(open)
  const fileId = cover?.fileId
  const listed = photos.find((photo) => photo.id === fileId)
  const detail = useFile(fileId, {
    enabled: open && !listed && (!loading || !!photos.length),
  })
  let gallery: GalleryImage[] = photos
  if (cover && fileId) {
    const head: GalleryImage =
      listed ??
      (detail.data
        ? galleryImage(detail.data)
        : {
            id: fileId,
            alt: name,
            thumbnail: cover.thumbnails.small || cover.thumbnails.medium || cover.thumbnails.large,
            loading: loading || detail.isFetching,
          })
    if (coverFirst) gallery = [head, ...photos.filter((photo) => photo.id !== fileId)]
    else if (!listed) gallery = [head, ...photos]
  }
  return { gallery, total, loading, retry }
}
