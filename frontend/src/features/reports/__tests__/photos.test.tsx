import { fireEvent, render, screen } from "@testing-library/react"
import { describe, it, expect } from "vitest"

import { PhotoSection } from "../components/PhotoSection"
import { coverToPhotos, filesToPhotos } from "../photos"

const thumbnails = { small: "/small", medium: "/medium", large: "/large" }
const cover = { fileId: "f1", source: "explicit" as const, thumbnails }
const image = { file: { id: "f1", title: "Camera" }, signedUrl: { url: "/original", thumbnails } }

describe("insurance photos", () => {
  it.each([
    ["item", filesToPhotos([image], "thumb")],
    ["location", coverToPhotos(cover, "thumb", "Camera")],
  ] as const)("uses the same responsive, uncropped variants in a %s report", (_, photos) => {
    render(<PhotoSection photos={photos} imageSize="thumb" />)
    const img = screen.getByRole("img", { name: "Camera" })
    expect(img).toHaveAttribute("src", "/medium")
    expect(img).toHaveAttribute("srcset", "/medium 1x, /large 2x")
    expect(img.parentElement?.querySelector('source[media="print"]')).toHaveAttribute(
      "srcset",
      "/large"
    )
    expect(img).toHaveClass("object-contain")
    expect(img.parentElement?.parentElement).toHaveClass("print:break-inside-avoid")
    fireEvent.error(img)
    expect(img).toHaveAttribute("src", "/large")
    fireEvent.error(img)
    expect(img).toHaveAttribute("src", "/small")
    fireEvent.error(img)
    expect(screen.queryByRole("img")).toBeNull()
    expect(screen.getByText("Camera")).toBeVisible()
  })
  it("uses the available variant without assuming every size exists", () => {
    expect(
      coverToPhotos(
        { ...cover, thumbnails: { large: "/large", small: "/small" } },
        "thumb",
        "Camera"
      )[0].url
    ).toBe("/large")
    expect(coverToPhotos({ ...cover, thumbnails: {} }, "thumb", "Camera")).toEqual([])
    expect(filesToPhotos([{ file: { id: "f1" } }], "thumb")).toEqual([])
    expect(filesToPhotos([image], "full")[0].url).toBe("/original")
    expect(coverToPhotos(cover, "full", "Camera")[0].url).toBe("/large")
  })
})
