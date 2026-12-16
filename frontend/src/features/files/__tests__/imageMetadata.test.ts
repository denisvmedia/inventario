import { readFileSync } from "node:fs"
import { resolve } from "node:path"
import { describe, expect, it } from "vitest"

import { METADATA_LIMIT } from "../embedded"
import { inspectImageResponse } from "../imageMetadata"

function original(file: string) {
  const bytes = readFileSync(resolve(__dirname, "../../../../..", "e2e/fixtures/metadata", file))
  return inspectImageResponse(new Response(bytes))
}

describe("reading a photo without decoding the pixels", () => {
  it("preserves the stored dimensions, EXIF orientation, fraction and offset", async () => {
    await expect(original("offset.jpg")).resolves.toEqual({
      kind: "photo",
      width: 32,
      height: 16,
      orientation: 6,
      make: "Sample",
      model: "Camera A",
      captured: "2022:03:04 12:34:56.120+05:30",
      gps: "0.5° N, 0.75° W",
    })
  })

  it("reads a PNG without inventing capture data", async () => {
    await expect(original("plain.png")).resolves.toEqual({ kind: "photo", width: 32, height: 16 })
  })

  it("distinguishes malformed headers and refused reads from missing tags", async () => {
    await expect(
      inspectImageResponse(new Response(new Uint8Array([0xff, 0xd8, 0xff])))
    ).rejects.toThrow()
    await expect(inspectImageResponse(new Response(null, { status: 403 }))).resolves.toBe(
      "unreadable"
    )
  })

  it("enforces both the advertised size and actual bytes read, including unknown size", async () => {
    const headers = { "Content-Length": String(METADATA_LIMIT + 1) }
    const advertised = new Response("short", { headers })
    await expect(inspectImageResponse(advertised)).resolves.toBe("large")
    expect(advertised.bodyUsed).toBe(false)
    const actual = new Response(new Uint8Array(METADATA_LIMIT + 1))
    await expect(inspectImageResponse(actual)).resolves.toBe("large")
  })
})
