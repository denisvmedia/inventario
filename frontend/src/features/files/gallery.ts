import type { ListedFile, URLData } from "./api"
import { isImageMime } from "./constants"

export function isInlineImage(mime: string | undefined) {
  const type = mime?.split(";")[0].trim().toLowerCase()
  return !!type && ["image/jpeg", "image/png", "image/gif", "image/webp"].includes(type)
}

// The signer can issue an inline URL even when the download handler must
// send an attachment. Only offer Open for go/internal/mimekit.IsInlineSafe.
export function inlinePreviewUrl(mime: string | undefined, signed?: URLData) {
  const type = mime?.split(";")[0].trim().toLowerCase()
  if (!isInlineImage(type) && type !== "application/pdf" && type !== "text/plain") return undefined
  return signed?.inline_url || undefined
}

export interface GalleryImage {
  id: string
  alt: string
  url?: string
  thumbnail?: string
  downloadUrl?: string
  loading?: boolean
}

export function galleryImage({ file, signedUrl }: ListedFile): GalleryImage {
  const thumbs = signedUrl?.thumbnails
  return {
    id: file.id,
    alt: file.title?.trim() || file.path?.trim() || file.id,
    url: inlinePreviewUrl(file.mime_type, signedUrl),
    thumbnail: thumbs?.small || thumbs?.medium || thumbs?.large,
    downloadUrl: signedUrl?.url,
  }
}

export function galleryImages(files: ListedFile[]) {
  return files.filter(({ file }) => isImageMime(file.mime_type)).map(galleryImage)
}
