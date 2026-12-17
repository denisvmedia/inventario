import { useEffect, useMemo } from "react"
import { useInfiniteQuery } from "@tanstack/react-query"

import { useCurrentGroup } from "@/features/group/GroupContext"
import { listFiles } from "./api"
import { galleryImages } from "./gallery"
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
