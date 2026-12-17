import type { CommodityCover } from "@/features/commodities/api"
import type { ListedFile } from "@/features/files/api"

import type { PhotoSize, ReportPhoto } from "./components/PhotoSection"

// Both reports draw thumbnails up to 300 CSS pixels across. Prefer the
// 300/600 pair over the original, including on high-density screens.
function reportPhoto(
  size: PhotoSize,
  name: string,
  thumbnails?: Record<string, string>,
  original?: string
): ReportPhoto[] {
  const { small, medium, large } = thumbnails ?? {}
  const url =
    size === "full" ? original || large || medium || small : medium || large || small || original
  if (!url) return []
  return [
    {
      url,
      name,
      highResolution: size === "thumb" && medium && large ? large : undefined,
      fallback: [large, medium, small].filter((src): src is string => !!src && src !== url),
    },
  ]
}

export function filesToPhotos(rows: ListedFile[], size: PhotoSize): ReportPhoto[] {
  return rows.flatMap(({ file, signedUrl }) =>
    reportPhoto(
      size,
      file.title?.trim() || file.path?.trim() || file.id,
      signedUrl?.thumbnails,
      signedUrl?.inline_url || signedUrl?.url
    )
  )
}

// Location mode has only the cover variants, even for Full size.
export function coverToPhotos(
  cover: CommodityCover | undefined,
  size: PhotoSize,
  name: string
): ReportPhoto[] {
  return reportPhoto(size, name, cover?.thumbnails)
}
