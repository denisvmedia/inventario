// Regenerates every image under .github/readme/: the screenshots README.md,
// README.cs.md and README.ru.md show, the logo copy and the social preview.
//
// Usage, from the repository root:
//
//   node e2e/readme-screenshots.mjs            build bin/inventario if it is missing
//   node e2e/readme-screenshots.mjs --build    rebuild it first (after a frontend or backend change)
//
// Needs Go, Node with `npm ci` run in e2e/ and frontend/, and Playwright's
// Chromium (`cd e2e && npx playwright install chromium`). oxipng
// (https://github.com/oxipng/oxipng, also `mise use oxipng`) compresses the
// PNGs losslessly: `oxipng -o 4 --strip safe .github/readme/*.png`. Without it
// on the PATH (or in OXIPNG) the PNGs stay as Chromium encodes them, about 10%
// larger.
//
// ONLY=items,item,add-item-ai,reports,phone limits a run to some screens.
//
// What one run does:
//
//   1. Builds bin/inventario with the embedded frontend (`make build-frontend`,
//      then `go build -tags with_frontend`) when it is missing or --build is
//      given. INVENTARIO_BIN points the script at another binary.
//   2. Starts it on a free port on 127.0.0.1 with an in-memory database, files
//      in a temporary directory and the mock AI provider, and seeds it
//      (POST /api/v1/seed, the data e2e/screenshots.mjs uses).
//   3. Replaces the room photos of the items the screenshots show with the
//      matching photos in e2e/readme/photos/ (sources and licenses in
//      SOURCES.md there), and pins each as the item's cover.
//   4. Captures each screen at 1440x900 in a light and a dark variant, with
//      the build's commit badge hidden. The phone screens (All Items, the
//      item, the menu) are captured at 390x844, scale 2, and placed side by
//      side on one 1440x900 tile, so that it lines up with the others.
//   5. Writes logo.svg with the mark's colors in sRGB hex, converted from the
//      oklch() values of docs/site/src/assets/logo.svg, and renders
//      social-preview.png (1280x640) from e2e/readme/social-preview.html.
//   6. Stops the server, deletes the temporary directory, compresses the PNGs
//      and checks their size. It fails when the images the READMEs show (both
//      variants) add up to more than 3 MB or the social preview is over 1 MB
//      (GitHub's limit), and warns about a screenshot over 300 KB. Lossless
//      PNG cannot keep a 1440x900 screen with ten photos under 300 KB.
//
// The script never touches the server on port 3333; it picks free ports.

import { execFileSync, spawn, spawnSync } from "node:child_process"
import {
  closeSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  openSync,
  readFileSync,
  readdirSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs"
import { createServer } from "node:net"
import { tmpdir } from "node:os"
import { dirname, join, resolve } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"

import { chromium } from "playwright"

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..")
const OUT = join(ROOT, ".github", "readme")
const PHOTOS = join(ROOT, "e2e", "readme", "photos")
const TEMPLATE = join(ROOT, "e2e", "readme", "social-preview.html")
const LOGO_SOURCE = join(ROOT, "docs", "site", "src", "assets", "logo.svg")
const BIN = process.env.INVENTARIO_BIN || join(ROOT, "bin", "inventario")

// The seeded administrator of the test-org tenant.
const EMAIL = "admin@test-org.com"
const PASSWORD = "TestPassword123"

// Seeded items and the photo each one gets. The first ten are the items on
// the first screen of All Items, sorted by name.
const ITEM_PHOTOS = {
  Bicycle: "bicycle.jpg",
  "Bookshelf Set": "bookshelf-set.jpg",
  "Camera Lens": "camera-lens.jpg",
  "Camping Equipment": "camping-equipment.jpg",
  "Coffee Table": "coffee-table.jpg",
  "Desk Chair": "desk-chair.jpg",
  "Desktop PC": "desktop-pc.jpg",
  Dishwasher: "dishwasher.jpg",
  "Ergonomic Chair": "ergonomic-chair.jpg",
  "Game Console": "game-console.jpg",
}
// The item the detail screenshot opens.
const DETAIL_ITEM = "Desktop PC"
// The photo the Fill with AI screenshot scans.
const SCAN_PHOTO = "headphones.jpg"

const KB = 1000
const BUDGET = { screenshot: 300 * KB, socialPreview: 1000 * KB, readme: 3000 * KB }

const THEMES = ["light", "dark"]
const DESKTOP = { width: 1440, height: 900 }
const PHONE = { width: 390, height: 844 }

const log = (...args) => console.log("readme-screenshots:", ...args)

// ---------------------------------------------------------------------------
// Colors
// ---------------------------------------------------------------------------

// oklch() to sRGB hex (CSS Color 4: OKLab to linear sRGB, then the sRGB
// transfer function). Out-of-gamut channels are clipped.
function oklchToHex(l, c, hue) {
  const h = (hue * Math.PI) / 180
  const a = c * Math.cos(h)
  const b = c * Math.sin(h)
  const l1 = (l + 0.3963377774 * a + 0.2158037573 * b) ** 3
  const m1 = (l - 0.1055613458 * a - 0.0638541728 * b) ** 3
  const s1 = (l - 0.0894841775 * a - 1.291485548 * b) ** 3
  const linear = [
    4.0767416621 * l1 - 3.3077115913 * m1 + 0.2309699292 * s1,
    -1.2684380046 * l1 + 2.6097574011 * m1 - 0.3413193965 * s1,
    -0.0041960863 * l1 - 0.7034186147 * m1 + 1.707614701 * s1,
  ]
  const encode = (x) => {
    const v = Math.min(1, Math.max(0, x))
    const srgb = v <= 0.0031308 ? 12.92 * v : 1.055 * v ** (1 / 2.4) - 0.055
    return Math.round(srgb * 255)
      .toString(16)
      .padStart(2, "0")
  }
  return `#${linear.map(encode).join("")}`
}

// Replaces every oklch(L C H) in a string with its hex value.
const oklchToHexIn = (text) =>
  text.replace(/oklch\(\s*([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*\)/g, (_, l, c, h) =>
    oklchToHex(Number(l), Number(c), Number(h))
  )

// The page background of the app (frontend/src/index.css, --background).
const PAGE_BACKGROUND = {
  light: oklchToHex(0.985, 0.004, 75),
  dark: oklchToHex(0.155, 0.01, 55),
}

// ---------------------------------------------------------------------------
// Server
// ---------------------------------------------------------------------------

function build() {
  log("building the frontend (make build-frontend)")
  execFileSync("make", ["build-frontend"], { cwd: ROOT, stdio: "inherit" })
  log("building bin/inventario with the embedded frontend")
  mkdirSync(dirname(BIN), { recursive: true })
  execFileSync("go", ["build", "-tags", "with_frontend", "-o", BIN, "."], {
    cwd: join(ROOT, "go", "cmd", "inventario"),
    stdio: "inherit",
  })
}

function freePort() {
  return new Promise((resolvePort, reject) => {
    const srv = createServer()
    srv.unref()
    srv.on("error", reject)
    srv.listen(0, "127.0.0.1", () => {
      const { port } = srv.address()
      srv.close(() => resolvePort(port))
    })
  })
}

async function waitFor(url, timeoutMs) {
  const deadline = Date.now() + timeoutMs
  for (;;) {
    let res
    try {
      res = await fetch(url)
    } catch {
      // not listening yet
    }
    if (res?.ok) return
    if (res?.status === 404) {
      // `make build-backend-nofe` writes the same bin/inventario without the UI.
      throw new Error(`${url} answers 404: ${BIN} has no embedded frontend; rerun with --build`)
    }
    if (Date.now() > deadline) throw new Error(`${url} did not answer in ${timeoutMs} ms`)
    await new Promise((r) => setTimeout(r, 250))
  }
}

async function startServer(dataDir) {
  const port = await freePort()
  const probePort = await freePort()
  const logPath = join(dataDir, "server.log")
  const logFd = openSync(logPath, "a")
  const child = spawn(
    BIN,
    [
      "run",
      "--db-dsn=memory://",
      `--addr=127.0.0.1:${port}`,
      `--probe-addr=127.0.0.1:${probePort}`,
      `--upload-location=file://${join(dataDir, "uploads")}?create_dir=1`,
      "--enable-seed-endpoint",
      "--no-auth-rate-limit",
      "--no-global-rate-limit",
      "--thumbnail-poll-interval=1s",
      "--ai-vision-provider=mock",
    ],
    {
      env: {
        ...process.env,
        // The seed fills the test-org tenant only.
        INVENTARIO_RUN_MEMORY_TENANT_SLUG: "test-org",
        INVENTARIO_RUN_AI_VISION_RATE_LIMIT_PER_HOUR: "0",
      },
      stdio: ["ignore", logFd, logFd],
    }
  )
  closeSync(logFd)
  const exited = new Promise((_, reject) => {
    // A binary that cannot be started emits only "error", never "exit".
    child.once("error", (err) => reject(new Error(`cannot start ${BIN}: ${err.message}`)))
    child.once("exit", (code, signal) =>
      reject(new Error(`the server exited (${signal ?? `code ${code}`}); its log is printed below`))
    )
  })
  // From the moment it is up, an exit is the one stopServer asks for.
  exited.catch(() => {})
  const baseURL = `http://127.0.0.1:${port}`
  try {
    await Promise.race([waitFor(`${baseURL}/login`, 60_000), exited])
  } catch (err) {
    await stopServer(child)
    throw err
  }
  log(`server up on ${baseURL}`)
  return { child, baseURL }
}

async function stopServer(child) {
  // exitCode stays null for a child a signal ended; signalCode is set then.
  if (child.exitCode !== null || child.signalCode !== null) return
  const exited = new Promise((r) => child.once("exit", r))
  child.kill("SIGTERM")
  const timer = setTimeout(() => child.kill("SIGKILL"), 10_000)
  await exited
  clearTimeout(timer)
}

// ---------------------------------------------------------------------------
// API
// ---------------------------------------------------------------------------

class API {
  constructor(baseURL) {
    this.base = `${baseURL}/api/v1`
  }

  async login() {
    const body = await this.call("POST", "/auth/login", {
      json: { email: EMAIL, password: PASSWORD },
    })
    this.token = body.access_token
    this.csrf = body.csrf_token
    this.userId = body.user.id
    this.defaultGroupId = body.user.default_group_id
  }

  async call(method, path, { json, jsonapi, form } = {}) {
    const headers = {}
    if (this.token) headers.Authorization = `Bearer ${this.token}`
    if (this.csrf && method !== "GET") headers["X-CSRF-Token"] = this.csrf
    let body
    if (json) {
      headers["Content-Type"] = "application/json"
      body = JSON.stringify(json)
    } else if (jsonapi) {
      headers["Content-Type"] = "application/vnd.api+json"
      body = JSON.stringify(jsonapi)
    } else if (form) {
      body = form
    }
    const res = await fetch(`${this.base}${path}`, { method, headers, body })
    const text = await res.text()
    if (!res.ok) throw new Error(`${method} ${path}: ${res.status} ${text.slice(0, 400)}`)
    return text ? JSON.parse(text) : null
  }
}

async function setUpData(baseURL) {
  log("seeding")
  await fetch(`${baseURL}/api/v1/seed`, { method: "POST" }).then((r) => {
    if (!r.ok) throw new Error(`seed failed: ${r.status}`)
  })
  const api = new API(baseURL)
  await api.login()
  const groups = await api.call("GET", "/groups")
  const group = groups.data.find((g) => g.id === api.defaultGroupId)
  const slug = group.attributes.slug
  const g = (path) => `/g/${slug}${path}`

  const list = await api.call("GET", g("/commodities?per_page=100"))
  const ids = Object.fromEntries(list.data.map((c) => [c.attributes.name, c.id]))

  for (const [name, photo] of Object.entries(ITEM_PHOTOS)) {
    const id = ids[name]
    if (!id) throw new Error(`the seed has no item named ${name}`)
    // Drop the room photos the seed attached.
    const files = await api.call(
      "GET",
      g(`/files?linked_entity_type=commodity&linked_entity_id=${id}&per_page=100`)
    )
    // The list holds the file rows themselves, not JSON:API resources.
    for (const file of files.data) {
      if (file.mime_type?.startsWith("image/")) {
        await api.call("DELETE", g(`/files/${file.id}`))
      }
    }
    const form = new FormData()
    form.append(
      "file",
      new Blob([readFileSync(join(PHOTOS, photo))], { type: "image/jpeg" }),
      photo
    )
    const uploaded = await api.call("POST", g("/uploads/file"), { form })
    await api.call("PUT", g(`/files/${uploaded.id}`), {
      jsonapi: {
        data: {
          id: uploaded.id,
          type: "files",
          attributes: { title: name, description: "", tags: [] },
        },
      },
    })
    await api.call("POST", g(`/files/${uploaded.id}/links`), {
      jsonapi: {
        data: {
          type: "file-links",
          attributes: { entity_type: "commodity", entity_id: id, meta: "images" },
        },
      },
    })
    await api.call("PATCH", g(`/commodities/${id}/cover`), {
      jsonapi: { data: { type: "commodity_cover", attributes: { file_id: uploaded.id } } },
    })
  }
  log(`replaced the photos of ${Object.keys(ITEM_PHOTOS).length} items`)
  return { slug, userId: api.userId, detailId: ids[DETAIL_ITEM] }
}

// ---------------------------------------------------------------------------
// Capture
// ---------------------------------------------------------------------------

// Hides the build's commit badge (frontend/src/components/CommitBadge.tsx)
// and the text cursor.
const CAPTURE_CSS = `
  [data-testid="commit-badge"] { display: none !important; }
  * { caret-color: transparent !important; }
`

async function newPage(browser, baseURL, data, theme, { phone = false } = {}) {
  const context = await browser.newContext({
    baseURL,
    viewport: phone ? PHONE : DESKTOP,
    deviceScaleFactor: phone ? 2 : 1,
    isMobile: phone,
    hasTouch: phone,
    colorScheme: theme,
    locale: "en-US",
    timezoneId: "UTC",
  })
  await context.addInitScript(
    ({ css, userId }) => {
      // The onboarding tour would cover the first screen.
      localStorage.setItem(`inventario-tour-seen-v1:${userId}`, "1")
      document.addEventListener("DOMContentLoaded", () => {
        const style = document.createElement("style")
        style.textContent = css
        document.head.appendChild(style)
      })
    },
    { css: CAPTURE_CSS, userId: data.userId }
  )
  const page = await context.newPage()
  page.on("pageerror", (err) => console.error("page error:", err.message))
  await page.goto("/login")
  await page.fill('input[type="email"]', EMAIL)
  await page.fill('input[type="password"]', PASSWORD)
  await page.click('button[type="submit"]')
  await page.waitForURL((url) => !url.pathname.startsWith("/login"), { timeout: 20_000 })
  return { context, page }
}

// Waits until the page shows no spinner and no image placeholder, every image
// in view has loaded, and nothing is hovered or focused.
async function settle(page) {
  try {
    await page.waitForLoadState("networkidle", { timeout: 10_000 })
  } catch {
    // some pages keep a request open
  }
  await page.waitForFunction(
    () => {
      // Lazy images below the fold never load, so only what is in view counts.
      const inView = (el) => {
        const r = el.getBoundingClientRect()
        return (
          r.width > 0 && r.bottom > 0 && r.top < innerHeight && r.right > 0 && r.left < innerWidth
        )
      }
      const busy = document.querySelectorAll(
        '.animate-spin, [data-slot="fade-in-image-placeholder"]'
      )
      return (
        ![...busy].some(inView) &&
        [...document.images].every((img) => !inView(img) || (img.complete && img.naturalWidth > 0))
      )
    },
    undefined,
    { timeout: 30_000 }
  )
  await page.mouse.move(0, 0)
  await page.evaluate(
    () => document.activeElement instanceof HTMLElement && document.activeElement.blur()
  )
  await page.waitForTimeout(600)
}

async function shoot(page, path) {
  await page.screenshot({ path })
  log(`wrote ${relativeToRoot(path)}`)
}

const relativeToRoot = (path) => path.slice(ROOT.length + 1)

const SCREENS = {
  // The hero: All Items in card view.
  async items(page, data) {
    await page.goto(`/g/${data.slug}/commodities`)
    await page.getByRole("heading", { name: "All Items" }).waitFor()
    await settle(page)
  },

  // The detail page of one item, with its photo, warranty and files.
  async item(page, data) {
    await page.goto(`/g/${data.slug}/commodities/${data.detailId}`)
    await page.getByRole("heading", { name: DETAIL_ITEM }).first().waitFor()
    await settle(page)
  },

  // Add item, Fill with AI, after scanning a photo of the item.
  async "add-item-ai"(page, data) {
    await page.goto(`/g/${data.slug}/commodities`)
    await page.getByRole("heading", { name: "All Items" }).waitFor()
    await settle(page)
    await page.getByTestId("commodities-add-button").click()
    const dialog = page.getByRole("dialog")
    await dialog.waitFor()
    await dialog.locator('input[type="file"]').first().setInputFiles(join(PHOTOS, SCAN_PHOTO))
    await page.waitForTimeout(500)
    await settle(page)
  },

  // Reports & Analytics: the group overview on its Analytics page.
  async reports(page, data) {
    await page.goto(`/g/${data.slug}/reports/analytics`)
    await page.getByRole("heading", { level: 1 }).first().waitFor()
    await settle(page)
  },
}

// Phone screens: All Items, the item, and the navigation drawer. The README
// shows them side by side on one canvas of the desktop size, so that the tile
// lines up with the desktop screenshots next to it.
const PHONE_SCREENS = {
  items: SCREENS.items,
  item: SCREENS.item,
  async menu(page, data) {
    await SCREENS.items(page, data)
    await page.locator('[data-sidebar="trigger"]').first().click()
    await page.getByRole("dialog").waitFor()
    await settle(page)
  },
}

async function phoneTile(browser, theme, shots, path) {
  const page = await browser.newPage({ viewport: DESKTOP, deviceScaleFactor: 1 })
  const border = theme === "light" ? "rgba(0,0,0,.14)" : "rgba(255,255,255,.18)"
  const imgs = shots
    .map(
      (shot) => `<img src="data:image/png;base64,${readFileSync(shot).toString("base64")}" alt="">`
    )
    .join("")
  await page.setContent(`<!doctype html>
    <html><head><style>
      body { margin: 0; height: 100vh; display: flex; gap: 56px; align-items: center; justify-content: center;
             background: ${PAGE_BACKGROUND[theme]}; }
      img { height: 800px; border-radius: 28px; border: 1px solid ${border}; }
    </style></head><body>${imgs}</body></html>`)
  await page.waitForFunction(() =>
    [...document.images].every((img) => img.complete && img.naturalWidth > 0)
  )
  await page.screenshot({ path })
  await page.close()
  log(`wrote ${relativeToRoot(path)}`)
}

async function capture(browser, baseURL, data, workDir) {
  const only = process.env.ONLY?.split(",")
  for (const theme of THEMES) {
    const { context, page } = await newPage(browser, baseURL, data, theme)
    for (const [name, open] of Object.entries(SCREENS)) {
      if (only && !only.includes(name)) continue
      await open(page, data)
      await shoot(page, join(OUT, `${name}-${theme}.png`))
      await page.keyboard.press("Escape")
    }
    await context.close()

    if (only && !only.includes("phone")) continue
    const phone = await newPage(browser, baseURL, data, theme, { phone: true })
    const shots = []
    for (const [name, open] of Object.entries(PHONE_SCREENS)) {
      await open(phone.page, data)
      const shot = join(workDir, `phone-${name}-${theme}.png`)
      await phone.page.screenshot({ path: shot })
      shots.push(shot)
    }
    await phone.context.close()
    await phoneTile(browser, theme, shots, join(OUT, `phone-${theme}.png`))
  }
}

// ---------------------------------------------------------------------------
// Logo and social preview
// ---------------------------------------------------------------------------

function writeLogo() {
  const source = readFileSync(LOGO_SOURCE, "utf8")
  const svg = `<!-- Written by e2e/readme-screenshots.mjs from docs/site/src/assets/logo.svg, with the colors in sRGB hex. -->\n${oklchToHexIn(source)}`
  if (svg.includes("oklch("))
    throw new Error(`${LOGO_SOURCE} has a color this script cannot convert`)
  const path = join(OUT, "logo.svg")
  writeFileSync(path, svg)
  log(`wrote ${relativeToRoot(path)}`)
  return svg
}

// The template loads logo.svg and items-light.png from .github/readme/ by
// relative path, so both have to be written first.
async function socialPreview(browser) {
  const page = await browser.newPage({
    viewport: { width: 1280, height: 640 },
    deviceScaleFactor: 1,
  })
  await page.goto(pathToFileURL(TEMPLATE).href)
  await page.waitForFunction(() =>
    [...document.images].every((img) => img.complete && img.naturalWidth > 0)
  )
  const path = join(OUT, "social-preview.png")
  await page.screenshot({ path })
  await page.close()
  log(`wrote ${relativeToRoot(path)}`)
}

// ---------------------------------------------------------------------------
// Size
// ---------------------------------------------------------------------------

function compress() {
  const oxipng = process.env.OXIPNG || "oxipng"
  if (spawnSync(oxipng, ["--version"]).status !== 0) {
    log("oxipng not found: the PNGs stay as Chromium wrote them")
    return
  }
  const pngs = readdirSync(OUT)
    .filter((f) => f.endsWith(".png"))
    .map((f) => join(OUT, f))
  execFileSync(oxipng, ["-o", "4", "--strip", "safe", "--quiet", ...pngs], { stdio: "inherit" })
  log(`compressed ${pngs.length} PNGs losslessly with oxipng`)
}

function checkBudget() {
  let readme = 0
  const errors = []
  for (const file of readdirSync(OUT).sort()) {
    const size = statSync(join(OUT, file)).size
    let note = ""
    if (file === "social-preview.png") {
      if (size > BUDGET.socialPreview) errors.push(`${file} is over 1 MB`)
      note = "  not shown in the README"
    } else {
      readme += size
      if (size > BUDGET.screenshot) note = "  over 300 KB"
    }
    console.log(`  ${file.padEnd(24)} ${(size / KB).toFixed(0).padStart(5)} KB${note}`)
  }
  console.log(`  ${"README images".padEnd(24)} ${(readme / KB).toFixed(0).padStart(5)} KB`)
  if (readme > BUDGET.readme) errors.push("the README images add up to more than 3 MB")
  if (errors.length) throw new Error(errors.join("; "))
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------

// The temporary directory goes away with the run, so a failure prints the end
// of the server's log first.
function printServerLog(path) {
  const text = existsSync(path) ? readFileSync(path, "utf8").trimEnd() : ""
  if (!text) return
  const lines = text.split("\n")
  console.error(`--- last ${Math.min(lines.length, 40)} lines of the server log ---`)
  console.error(lines.slice(-40).join("\n"))
  console.error("---")
}

async function main() {
  const args = new Set(process.argv.slice(2))
  if (args.has("--help") || args.has("-h")) {
    console.log(readFileSync(fileURLToPath(import.meta.url), "utf8").split("\n\n")[0])
    return
  }
  if (args.has("--build") || !existsSync(BIN)) build()
  mkdirSync(OUT, { recursive: true })

  const dataDir = mkdtempSync(join(tmpdir(), "inventario-readme-"))
  // Ctrl-C reaches the server through the process group; the directory stays
  // unless it is removed here.
  process.once("SIGINT", () => {
    rmSync(dataDir, { recursive: true, force: true })
    process.exit(130)
  })
  let server
  let browser
  try {
    server = await startServer(dataDir)
    const data = await setUpData(server.baseURL)
    browser = await chromium.launch()
    await capture(browser, server.baseURL, data, dataDir)
    writeLogo()
    await socialPreview(browser)
  } catch (err) {
    printServerLog(join(dataDir, "server.log"))
    throw err
  } finally {
    await browser?.close()
    if (server) await stopServer(server.child)
    rmSync(dataDir, { recursive: true, force: true })
  }
  compress()
  checkBudget()
  log(`done: ${readdirSync(OUT).length} files in ${relativeToRoot(OUT)}/`)
}

main().catch((err) => {
  console.error(err)
  process.exit(1)
})
