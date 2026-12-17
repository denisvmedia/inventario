import { afterEach, describe, expect, it, vi } from "vitest"

import { docsPageUrl } from "@/lib/docs-url"

afterEach(() => {
  vi.unstubAllGlobals()
})

describe("docsPageUrl", () => {
  it("links a release build to the docs of its tag", () => {
    expect(docsPageUrl("backup-and-restore", "what-a-backup-includes", "v0.3.0")).toBe(
      "https://denisvmedia.github.io/inventario/v0.3.0/backup-and-restore/#what-a-backup-includes"
    )
    expect(docsPageUrl("items", undefined, "1.2")).toBe(
      "https://denisvmedia.github.io/inventario/v1.2/items/"
    )
  })

  it.each(["dev", "edge", "pr-123", "v0.3.0-4-gabc1234-dirty", "v1.0.0-rc.1"])(
    "links the build %s to the edge docs",
    (version) => {
      expect(docsPageUrl("backup-and-restore", undefined, version)).toBe(
        "https://denisvmedia.github.io/inventario/edge/backup-and-restore/"
      )
    }
  )

  it("reads the injected build version by default", () => {
    vi.stubGlobal("__APP_VERSION__", "v0.2.2")
    expect(docsPageUrl("trash")).toBe("https://denisvmedia.github.io/inventario/v0.2.2/trash/")
  })
})
