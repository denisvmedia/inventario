import { appVersion } from "@/lib/app-version"

// Root of the published user documentation (Astro Starlight on GitHub Pages,
// #2146). Each version is a folder under it: a release tag ("v0.3.0") or
// "edge" for master. The root itself only redirects to the default version,
// so a link to one page has to name the folder.
const DOCS_ROOT = "https://denisvmedia.github.io/inventario/"

// A release tag as the docs workflow names its folders: vX.Y or vX.Y.Z,
// with no pre-release or build suffix.
const RELEASE_TAG = /^v?(\d+\.\d+(?:\.\d+)?)$/

// docsPageUrl links to a page of the user documentation written for the
// running build: the folder of its release tag, or edge for any other build
// ("dev", "edge", "pr-123", a `git describe` version). `page` is the page's
// slug ("backup-and-restore"), `anchor` a heading id on it.
export function docsPageUrl(page: string, anchor?: string, version: string = appVersion()): string {
  const match = RELEASE_TAG.exec(version.trim())
  const folder = match ? `v${match[1]}` : "edge"
  return `${DOCS_ROOT}${folder}/${page}/${anchor ? `#${anchor}` : ""}`
}
