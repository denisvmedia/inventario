import { createReader } from "exifreader/core"
import { jpeg, png } from "exifreader/formats"
import {
  DateTimeOriginal,
  GPSLatitude,
  GPSLatitudeRef,
  GPSLongitude,
  GPSLongitudeRef,
  Make,
  Model,
  OffsetTimeOriginal,
  Orientation,
  SubSecTimeOriginal,
} from "exifreader/tags/exif"

import { type EmbeddedPhoto, type Inspection, METADATA_LIMIT, sourceText } from "./embedded"

const reader = createReader({
  formats: [jpeg, png],
  tags: [
    DateTimeOriginal,
    OffsetTimeOriginal,
    SubSecTimeOriginal,
    Make,
    Model,
    Orientation,
    GPSLatitude,
    GPSLatitudeRef,
    GPSLongitude,
    GPSLongitudeRef,
  ],
})

async function inspectImage(bytes: ArrayBuffer): Promise<EmbeddedPhoto> {
  const { file, png, exif } = await reader.load(bytes)
  const width = file?.["Image Width"]?.value ?? png?.["Image Width"]?.value
  const height = file?.["Image Height"]?.value ?? png?.["Image Height"]?.value
  if (typeof width !== "number" || typeof height !== "number" || width <= 0 || height <= 0) {
    throw new Error("Missing image dimensions")
  }

  const time = sourceText(exif?.DateTimeOriginal?.value)
  const fraction = sourceText(exif?.SubSecTimeOriginal?.value)
  const offset = sourceText(exif?.OffsetTimeOriginal?.value)
  const captured = time ? time + (fraction ? "." + fraction : "") + (offset ?? "") : undefined
  const lat = exif?.GPSLatitude?.description
  const lon = exif?.GPSLongitude?.description
  const ns = exif?.GPSLatitudeRef?.value[0]
  const ew = exif?.GPSLongitudeRef?.value[0]

  return {
    kind: "photo",
    width,
    height,
    orientation: typeof exif?.Orientation?.value === "number" ? exif.Orientation.value : undefined,
    make: sourceText(exif?.Make?.value),
    model: sourceText(exif?.Model?.value),
    captured,
    gps:
      lat !== undefined &&
      lat >= 0 &&
      lat <= 90 &&
      lon !== undefined &&
      lon >= 0 &&
      lon <= 180 &&
      (ns === "N" || ns === "S") &&
      (ew === "E" || ew === "W")
        ? `${lat}° ${ns}, ${lon}° ${ew}`
        : undefined,
  }
}

export async function inspectImageResponse(response: Response): Promise<Inspection> {
  if (!response.ok || !response.body) return "unreadable"
  if (Number(response.headers.get("content-length")) > METADATA_LIMIT) return "large"

  // Imported files can have unknown size. Bound the actual body as well.
  const reader = response.body.getReader()
  const chunks: Uint8Array[] = []
  let length = 0
  for (;;) {
    const { done, value } = await reader.read()
    if (done) break
    length += value.byteLength
    if (length > METADATA_LIMIT) return "large"
    chunks.push(value)
  }
  const bytes = new Uint8Array(length)
  let offset = 0
  for (const chunk of chunks) {
    bytes.set(chunk, offset)
    offset += chunk.byteLength
  }
  return inspectImage(bytes.buffer)
}
