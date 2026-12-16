import { afterEach, beforeAll, describe, expect, it, vi } from "vitest"
import { render, screen } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { OriginalMetadata } from "@/components/files/OriginalMetadata"
import { METADATA_LIMIT, type PdfPromiseRef } from "@/features/files/embedded"
import { initI18n } from "@/i18n"

beforeAll(async () => {
  await initI18n()
})
afterEach(() => {
  vi.unstubAllGlobals()
})

describe("original file metadata", () => {
  it.each([
    ["text/plain", "/document", 40, /JPEG, PNG and PDF/],
    ["image/png", "/image", METADATA_LIMIT + 1, /up to 16 MiB/],
    ["image/jpeg", undefined, 40, /Couldn’t read this file/],
    ["application/pdf", "/file", 40, /Couldn’t read this file/],
  ] as const)(
    "shows the correct fallback for %s without requesting bytes",
    async (mime, url, size, message) => {
      const user = userEvent.setup()
      const worker = vi.fn()
      vi.stubGlobal("Worker", worker)
      render(<OriginalMetadata mime={mime} url={url} size={size} pdfRef={{ current: null }} />)
      await user.click(screen.getByTestId("original-metadata"))
      expect(await screen.findByText(message)).toBeVisible()
      expect(worker).not.toHaveBeenCalled()
    }
  )

  it("uses the already open PDF on request, with an XMP fallback and no assumed time zone", async () => {
    const user = userEvent.setup()
    const getMetadata = vi.fn().mockResolvedValue({
      info: { Title: "Source title", CreationDate: "D:202311" },
      metadata: {
        get: (name: string) =>
          (
            ({
              "dc:title": "Fallback title",
              "dc:creator": ["Author A", "Author B"],
              "xmp:modifydate": "2024-06-07T08:09:10+02:00",
            }) as Record<string, unknown>
          )[name],
      },
    })
    const pdfRef: PdfPromiseRef = { current: Promise.resolve({ getMetadata, numPages: 4 }) }
    render(<OriginalMetadata mime="application/pdf" url="/original" pdfRef={pdfRef} />)
    expect(getMetadata).not.toHaveBeenCalled()
    await user.click(screen.getByTestId("original-metadata"))
    expect(await screen.findByText("Source title")).toBeVisible()
    expect(screen.getByText("Author A, Author B")).toBeVisible()
    expect(screen.getByText("2024-06-07T08:09:10+02:00")).toBeVisible()
    expect(screen.getByText("(time zone unknown)").parentElement).toHaveTextContent("D:202311")
    expect(getMetadata).toHaveBeenCalledOnce()
  })

  it("terminates a pending image read on close", async () => {
    const user = userEvent.setup()
    const terminate = vi.fn()
    const postMessage = vi.fn()
    vi.stubGlobal(
      "Worker",
      class {
        postMessage = postMessage
        terminate = terminate
      }
    )
    render(<OriginalMetadata mime="image/jpeg" url="/original" pdfRef={{ current: null }} />)
    expect(postMessage).not.toHaveBeenCalled()
    await user.click(screen.getByTestId("original-metadata"))
    expect(await screen.findByText("Reading metadata…")).toBeVisible()
    expect(postMessage).toHaveBeenCalledWith("/original")
    await user.keyboard("{Escape}")
    expect(terminate).toHaveBeenCalledOnce()
  })
})
