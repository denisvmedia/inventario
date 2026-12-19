import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { HttpResponse, http } from "msw"
import { Route } from "react-router-dom"
import { screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"
import whatsNewMeta from "virtual:whats-new/meta"

import { AppSidebar } from "@/components/AppSidebar"
import { SidebarProvider } from "@/components/ui/sidebar"
import { AuthProvider } from "@/features/auth/AuthContext"
import { GroupProvider } from "@/features/group/GroupContext"
import {
  apiUrl,
  authHandlers,
  groupHandlers,
  inboxHandlers,
  loanHandlers,
  serviceHandlers,
  commodityHandlers,
  memberHandlers,
  savedViewHandlers,
  settingsHandlers,
} from "@/test/handlers"
import { stubImageLoading } from "@/test/image"
import { renderWithProviders } from "@/test/render"
import { WhenRoleKnown } from "@/test/role-known"
import { server } from "@/test/server"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"

// Mount AppSidebar inside the same provider chain Shell uses at runtime
// (AuthProvider -> GroupProvider -> SidebarProvider) so the test sees the
// same currentGroup / groups wiring the production sidebar does.
// With `waitForRole` the sidebar mounts once the caller's role in the group
// is known (WhenRoleKnown), so a missing role-gated entry means the role
// was read.
function renderSidebar(initialPath = "/no-group", { waitForRole = false, collapsed = false } = {}) {
  setAccessToken("good-token")
  const sidebar = <AppSidebar />
  const routePath = initialPath.startsWith("/g/")
    ? "/g/:groupSlug/*"
    : initialPath.startsWith("/groups/")
      ? "/groups/:groupId/*"
      : initialPath
  return renderWithProviders({
    initialPath,
    routes: (
      <Route
        path={routePath}
        element={
          <AuthProvider>
            <GroupProvider>
              <SidebarProvider defaultOpen={!collapsed}>
                {waitForRole ? <WhenRoleKnown>{sidebar}</WhenRoleKnown> : sidebar}
              </SidebarProvider>
            </GroupProvider>
          </AuthProvider>
        }
      />
    ),
  })
}

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
  // The sidebar lists the group's saved views, counts its inbox, and reads
  // the user's settings for the What's new dot.
  const seen = { whatsNewLastSeenVersion: whatsNewMeta.latestVersion ?? undefined }
  server.use(
    ...loanHandlers.listGroup("household"),
    ...serviceHandlers.listGroup("household"),
    ...commodityHandlers.list("household", []),
    ...loanHandlers.listGroup("office"),
    ...serviceHandlers.listGroup("office"),
    ...commodityHandlers.list("office", []),
    ...savedViewHandlers.none("household"),
    ...savedViewHandlers.none("office"),
    ...inboxHandlers.empty("household"),
    ...inboxHandlers.empty("office"),
    ...settingsHandlers.backend("household", seen).handlers,
    ...settingsHandlers.backend("office", seen).handlers
  )
})

describe("<AppSidebar /> — group-section gating (#1886)", () => {
  it("hides Inventory + Group sections when the user belongs to no groups", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.empty())
    renderSidebar("/no-group")
    // Personal always renders unconditionally. The Inventory + Group
    // sections render during the in-flight window (groups === undefined)
    // and only retract once /groups resolves []. Wait for the retract
    // explicitly so the test isn't reading the loading-state snapshot.
    await waitFor(() =>
      expect(screen.queryByTestId("sidebar-inventory-group")).not.toBeInTheDocument()
    )
    expect(screen.queryByTestId("sidebar-manage-group")).not.toBeInTheDocument()
    expect(screen.getByText("Personal")).toBeInTheDocument()
  })

  it("renders all three sections when the user has at least one group", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    renderSidebar("/g/household")
    await waitFor(() => expect(screen.getByTestId("sidebar-inventory-group")).toBeInTheDocument())
    expect(screen.getByTestId("sidebar-manage-group")).toBeInTheDocument()
    expect(screen.getByText("Personal")).toBeInTheDocument()
  })

  it("keeps the group sections rendered while /groups is still loading", async () => {
    // Hang the /groups response so we observe the in-flight state and
    // verify we don't flash the sections off and back on. A never-
    // resolving handler keeps `groups === undefined` for the entirety
    // of the test, which is exactly the loading branch the gate covers.
    server.use(
      ...authHandlers.signedIn(),
      http.get(apiUrl("/groups"), () => new Promise<never>(() => {}))
    )
    renderSidebar("/no-group")
    // Personal renders unconditionally — using it as the readiness probe
    // so the assertion isn't racing the first render.
    await waitFor(() => expect(screen.getByText("Personal")).toBeInTheDocument())
    // groups hasn't resolved, so the section headers must still be in
    // the DOM. If they weren't, the user would see "no sections" briefly
    // and then "sections appear" once /groups lands.
    expect(screen.getByTestId("sidebar-inventory-group")).toBeInTheDocument()
    expect(screen.getByTestId("sidebar-manage-group")).toBeInTheDocument()
  })

  // #1384 — the help entry point. It sits in the footer rather than in the
  // Personal section because it resolves to the same page as Preferences, and
  // the nav rows match on pathname alone, so two rows pointing at /settings
  // would light up together.
  //
  // The group query is withGroupQuery's job and is covered in its own tests
  // (including the case this call site introduces: a path that already
  // carries a query).
  it("links Help at the settings help section", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    renderSidebar("/g/household")
    const help = await screen.findByTestId("sidebar-help")
    expect(help.getAttribute("href")).toBe("/settings?section=help")
  })

  it("links Trash as the last row of the Group section", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    const user = userEvent.setup()
    renderSidebar("/g/household")
    const manage = await screen.findByTestId("sidebar-manage-group")
    await user.click(within(manage).getByRole("button", { name: "Group" }))
    // The rows render once the group resolves.
    const links = await within(manage).findAllByRole("link")
    const trash = links[links.length - 1]
    expect(trash).toHaveTextContent("Trash")
    expect(trash.getAttribute("href")).toBe("/g/household/trash")
  })

  it("offers Help to a user with no group", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list([]))
    renderSidebar("/no-group")
    const help = await screen.findByTestId("sidebar-help")
    expect(help.getAttribute("href")).toBe("/settings?section=help")
  })
})

describe("<AppSidebar /> — Add item by role (#2886)", () => {
  // The server takes item writes from users, admins and owners.
  it("offers Add item to a user", async () => {
    server.use(...groupHandlers.list(), ...memberHandlers.asRole("g1", "user"))
    renderSidebar("/g/household", { waitForRole: true })
    expect(await screen.findByTestId("sidebar-add-item")).toBeInTheDocument()
  })

  it("offers a viewer no Add item", async () => {
    server.use(...groupHandlers.list(), ...memberHandlers.asRole("g1", "viewer"))
    renderSidebar("/g/household", { waitForRole: true })
    expect(await screen.findByTestId("sidebar-inventory-group")).toBeInTheDocument()
    expect(screen.queryByTestId("sidebar-add-item")).not.toBeInTheDocument()
  })
})

describe("<AppSidebar /> — user menu avatar (#1382)", () => {
  afterEach(() => {
    vi.unstubAllGlobals()
  })

  it("shows the initials when the user has no photo", async () => {
    server.use(
      ...authHandlers.signedIn({ user: { name: "Alex Johnson" } }),
      ...groupHandlers.empty()
    )
    renderSidebar("/no-group")
    const avatar = await screen.findByTestId("user-menu-avatar")
    await waitFor(() =>
      expect(within(avatar).getByTestId("user-avatar-initials")).toHaveTextContent("AJ")
    )
  })

  it("shows the photo when the user has one", async () => {
    stubImageLoading()
    server.use(
      ...authHandlers.signedIn({
        user: { name: "Alex Johnson", avatar_url: "/api/v1/avatars/u1?sig=a" },
      }),
      ...groupHandlers.empty()
    )
    renderSidebar("/no-group")
    const avatar = await screen.findByTestId("user-menu-avatar")
    await waitFor(() =>
      expect(within(avatar).getByTestId("user-avatar-image")).toHaveAttribute(
        "src",
        "/api/v1/avatars/u1?sig=a"
      )
    )
  })
})

describe("<AppSidebar /> — saved views", () => {
  it("lists the views pinned to the sidebar with their item counts", async () => {
    server.use(
      ...authHandlers.signedIn(),
      ...groupHandlers.list(),
      ...savedViewHandlers.list("household", [
        { id: "sv1", name: "Expiring", query: "warranty_status=expiring", show_in_sidebar: true },
        { id: "sv2", name: "Not pinned", query: "lent_out=true", show_in_sidebar: false },
      ]),
      ...savedViewHandlers.counts("household", { sv1: 7, sv2: 3 })
    )
    renderSidebar("/g/household")

    const section = await screen.findByTestId("sidebar-saved-views")
    const links = within(section).getAllByTestId("sidebar-saved-view")
    expect(links).toHaveLength(1)
    expect(links[0]).toHaveTextContent("Expiring")
    const href = links[0].getAttribute("href") ?? ""
    expect(href).toContain("/g/household/commodities?")
    expect(href).toContain("saved_view=sv1")
    expect(href).toContain("warranty=expiring")
    await waitFor(() =>
      expect(within(section).getByTestId("sidebar-saved-view-count")).toHaveTextContent("7")
    )
    expect(within(section).getByTestId("sidebar-saved-views-manage")).toHaveAttribute(
      "href",
      "/g/household/views"
    )
  })

  // The list would drop the condition it cannot read and show more than the
  // view, so the entry is not a link.
  it("lists a view whose stored query cannot run without a link", async () => {
    server.use(
      ...authHandlers.signedIn(),
      ...groupHandlers.list(),
      ...savedViewHandlers.list("household", [
        {
          id: "sv3",
          name: "Old warranties",
          query: "type=electronics&warranty_expires_before=2026-12-01",
          show_in_sidebar: true,
          query_error: { parameter: "warranty_expires_before", reason: "is not available" },
        },
      ]),
      ...savedViewHandlers.counts("household", {})
    )
    renderSidebar("/g/household")

    const section = await screen.findByTestId("sidebar-saved-views")
    const entry = within(section).getByTestId("sidebar-saved-view-unavailable")
    expect(entry).toHaveTextContent("Old warranties")
    expect(entry).toHaveAttribute("aria-disabled", "true")
    expect(entry.closest("a")).toBeNull()
    expect(within(entry).getByRole("img", { name: "Needs an update" })).toBeInTheDocument()
    expect(within(section).queryByTestId("sidebar-saved-view")).not.toBeInTheDocument()
  })

  it("leaves the section out while no view is pinned", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    renderSidebar("/g/household")
    await waitFor(() => expect(screen.getByTestId("sidebar-inventory-group")).toBeInTheDocument())
    expect(screen.queryByTestId("sidebar-saved-views")).not.toBeInTheDocument()
  })
})

describe("<AppSidebar /> — inbox (#2794)", () => {
  it.each([
    ["locations", "Locations"],
    ["locations/home/edit", "Locations"],
    ["areas/room?view=grid", "Locations"],
    ["areas/room/edit", "Locations"],
    ["commodities?location=home", "All Items"],
  ])("highlights a single section on %s", async (path, label) => {
    server.use(
      ...authHandlers.signedIn(),
      ...groupHandlers.list([{ id: "g1", slug: "household", name: "Household" }])
    )
    renderSidebar(`/g/household/${path}`)
    const inventory = await screen.findByTestId("sidebar-inventory-group")
    const link = await within(inventory).findByRole("link", { current: "page" })
    expect(link).toHaveTextContent(label)
    expect(link).toHaveAttribute("data-active", "true")
  })

  it("links the inbox first under Follow-up and shows the server's count", async () => {
    const fake = inboxHandlers.backend("household", [
      inboxHandlers.draft("d1", "Drill"),
      inboxHandlers.draft("d2", "Lamp"),
      inboxHandlers.itemDraft("c1", "Bike"),
    ])
    server.use(...authHandlers.signedIn(), ...groupHandlers.list(), ...fake.handlers)
    renderSidebar("/g/household")

    const followUp = await screen.findByTestId("sidebar-followup-group")
    // The rows render once the groups resolve.
    // The count is part of the link's name; the badge itself is hidden
    // from screen readers.
    await within(followUp).findByRole("link", { name: "Inbox, 3 need attention" })
    const links = within(followUp).getAllByRole("link")
    expect(links[0]).toHaveTextContent("Inbox")
    expect(links[0]).toHaveAttribute("href", "/g/household/inbox")
    expect(await within(followUp).findByTestId("sidebar-inbox-count")).toHaveTextContent("3")
  })

  it("announces counts once and uses one row per visible status", async () => {
    const queries: string[] = []
    const totals = (kind: string) =>
      http.get(apiUrl(`/g/household/${kind}`), ({ request }) => {
        const params = new URL(request.url).searchParams
        queries.push(params.toString())
        const total =
          kind === "commodities"
            ? 61
            : params.get("state") === "open"
              ? 107
              : kind === "loans"
                ? 3
                : 0
        return HttpResponse.json({ data: [], meta: { total, commodities: total } })
      })
    server.use(
      ...authHandlers.signedIn(),
      ...groupHandlers.list(),
      totals("loans"),
      totals("services"),
      totals("commodities")
    )
    renderSidebar("/g/household")
    const followUp = await screen.findByTestId("sidebar-followup-group")
    const late = await within(followUp).findByRole("link", {
      name: "Lent out, 107 open, 3 overdue",
    })
    expect(late).toHaveTextContent("Lent out (107) (3)")
    expect(late.querySelector(".font-bold .text-destructive")).toHaveTextContent("(3)")
    const service = await within(followUp).findByRole("link", {
      name: "In service, 107 open, 0 overdue",
    })
    expect(service.querySelector(".font-bold")).toBeNull()
    await within(followUp).findByRole("link", { name: "Warranties, 61 expiring soon" })
    expect(queries).toHaveLength(5)
    expect(queries.every((q) => new URLSearchParams(q).get("per_page") === "1")).toBe(true)
    const warranty = queries.find((q) => q.includes("warranty_status=expiring"))
    expect(warranty).toContain("include_inactive=false")
  })

  it("shows no count while the inbox is empty", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    renderSidebar("/g/household")
    const followUp = await screen.findByTestId("sidebar-followup-group")
    expect(await within(followUp).findByRole("link", { name: "Inbox" })).toBeInTheDocument()
    expect(within(followUp).queryByTestId("sidebar-inbox-count")).not.toBeInTheDocument()
  })
})

describe("<AppSidebar /> — What's new dot (#1386)", () => {
  it("marks Help while the build has a release the user has not seen", async () => {
    server.use(
      ...authHandlers.signedIn(),
      ...groupHandlers.list(),
      ...settingsHandlers.backend("household", { whatsNewLastSeenVersion: "0.0.1" }).handlers
    )
    renderSidebar("/g/household")
    expect(await screen.findByTestId("sidebar-help-unread")).toBeInTheDocument()
    expect(screen.getByTestId("sidebar-help")).toHaveAccessibleName("Help, new release")
  })

  it("marks Help for a user who never opened the page", async () => {
    server.use(
      ...authHandlers.signedIn(),
      ...groupHandlers.list(),
      ...settingsHandlers.backend("household").handlers
    )
    renderSidebar("/g/household")
    expect(await screen.findByTestId("sidebar-help-unread")).toBeInTheDocument()
  })

  // CHANGELOG.md decides whether the newest release has anything besides
  // Operators entries; the two tests below hold either way.
  it("leaves out a newer release with only Operators entries for a user", async () => {
    const fake = settingsHandlers.backend("household", {
      whatsNewLastSeenVersion: whatsNewMeta.latestUserVersion ?? undefined,
    })
    server.use(...authHandlers.signedIn(), ...groupHandlers.list(), ...fake.handlers)
    renderSidebar("/g/household")
    await waitFor(() => expect(fake.reads).toBeGreaterThan(0))
    await new Promise((r) => setTimeout(r, 50))
    expect(screen.queryByTestId("sidebar-help-unread")).not.toBeInTheDocument()
  })

  it("counts every newer release for a system administrator", async () => {
    const fake = settingsHandlers.backend("household", {
      whatsNewLastSeenVersion: whatsNewMeta.latestUserVersion ?? undefined,
    })
    server.use(
      ...authHandlers.signedIn({ user: { is_system_admin: true } }),
      ...groupHandlers.list(),
      ...fake.handlers
    )
    renderSidebar("/g/household")
    await waitFor(() => expect(fake.reads).toBeGreaterThan(0))
    if (whatsNewMeta.latestVersion !== whatsNewMeta.latestUserVersion) {
      expect(await screen.findByTestId("sidebar-help-unread")).toBeInTheDocument()
    } else {
      await new Promise((r) => setTimeout(r, 50))
      expect(screen.queryByTestId("sidebar-help-unread")).not.toBeInTheDocument()
    }
  })

  it("shows no dot once the newest release was seen", async () => {
    const fake = settingsHandlers.backend("household", {
      whatsNewLastSeenVersion: whatsNewMeta.latestVersion ?? undefined,
    })
    server.use(...authHandlers.signedIn(), ...groupHandlers.list(), ...fake.handlers)
    renderSidebar("/g/household")
    await waitFor(() => expect(fake.reads).toBeGreaterThan(0))
    await new Promise((r) => setTimeout(r, 50))
    expect(screen.queryByTestId("sidebar-help-unread")).not.toBeInTheDocument()
    expect(screen.getByTestId("sidebar-help")).toHaveAccessibleName("Help")
  })
})

describe("<AppSidebar /> — hidden sections (#1607)", () => {
  function linkTexts(section: HTMLElement): string[] {
    return within(section)
      .getAllByRole("link")
      .map((l) => (l.textContent ?? "").split(" (")[0])
  }

  it("lists every section while the group hides none", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    renderSidebar("/g/household")
    const followUp = await screen.findByTestId("sidebar-followup-group")
    await within(followUp).findByRole("link", { name: "Warranties" })
    expect(linkTexts(followUp)).toEqual([
      "Inbox",
      "Upcoming",
      "Warranties",
      "Maintenance",
      "Lent out",
      "In service",
    ])
  })

  it("leaves out the entries of the sections the group hides", async () => {
    server.use(
      ...authHandlers.signedIn(),
      ...groupHandlers.list([
        {
          id: "g1",
          slug: "household",
          name: "Household",
          hidden_sections: ["warranties", "maintenance"],
        },
        { id: "g2", slug: "office", name: "Office" },
      ])
    )
    renderSidebar("/g/household")
    const followUp = await screen.findByTestId("sidebar-followup-group")
    await within(followUp).findByRole("link", { name: /^Lent out/ })
    expect(linkTexts(followUp)).toEqual(["Inbox", "Upcoming", "Lent out"])
  })

  it("follows the setting of the group in the URL", async () => {
    server.use(
      ...authHandlers.signedIn(),
      ...groupHandlers.list([
        { id: "g1", slug: "household", name: "Household", hidden_sections: ["loans"] },
        { id: "g2", slug: "office", name: "Office", hidden_sections: ["upcoming"] },
      ])
    )
    renderSidebar("/g/office")
    const followUp = await screen.findByTestId("sidebar-followup-group")
    await within(followUp).findByRole("link", { name: /^Lent out/ })
    expect(linkTexts(followUp)).not.toContain("Upcoming")
  })
})

describe("<AppSidebar /> — sections (#3301)", () => {
  function labels(): string[] {
    return Array.from(document.querySelectorAll('[data-sidebar="group-label"]')).map(
      (el) => el.textContent ?? ""
    )
  }

  it("puts records and follow-up work first and folds the setup sections", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    renderSidebar("/g/household")
    const inventory = await screen.findByTestId("sidebar-inventory-group")
    await within(inventory).findByRole("link", { name: "Files" })
    expect(
      within(inventory)
        .getAllByRole("link")
        .map((l) => l.textContent)
    ).toEqual(["All Items", "Locations", "Files", "Reports & Analytics"])
    expect(labels()).toEqual(["Inventory", "Follow-up", "Catalog", "Group", "Personal"])
    const catalog = screen.getByTestId("sidebar-catalog-group")
    expect(within(catalog).getByRole("button", { name: "Catalog" })).toHaveAttribute(
      "aria-expanded",
      "false"
    )
    expect(within(catalog).queryByRole("link")).not.toBeInTheDocument()
    expect(
      within(screen.getByTestId("sidebar-manage-group")).queryByRole("link")
    ).not.toBeInTheDocument()
  })

  it("opens a folded section by keyboard and remembers it", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    const user = userEvent.setup()
    const view = renderSidebar("/g/household")
    const catalog = await screen.findByTestId("sidebar-catalog-group")
    const toggle = within(catalog).getByRole("button", { name: "Catalog" })
    toggle.focus()
    await user.keyboard("{Enter}")
    expect(toggle).toHaveAttribute("aria-expanded", "true")
    expect(
      within(catalog)
        .getAllByRole("link")
        .map((l) => l.textContent)
    ).toEqual(["Tags", "Sellers", "Item types", "Custom fields"])
    view.unmount()

    renderSidebar("/g/household")
    const again = await screen.findByTestId("sidebar-catalog-group")
    expect(await within(again).findByRole("link", { name: "Tags" })).toBeInTheDocument()
    expect(
      within(screen.getByTestId("sidebar-manage-group")).queryByRole("link")
    ).not.toBeInTheDocument()
  })

  it("opens the section of the current page and marks its row", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    renderSidebar("/g/household/exports/new")
    const manage = await screen.findByTestId("sidebar-manage-group")
    const backup = await within(manage).findByRole("link", { current: "page" })
    expect(backup).toHaveTextContent("Backup")
    expect(within(manage).getByRole("button", { name: "Group" })).toHaveAttribute(
      "aria-expanded",
      "true"
    )
  })

  it("keeps only the member's own choice, not a section opened for the page", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    const user = userEvent.setup()
    renderSidebar("/g/household/trash")
    const manage = await screen.findByTestId("sidebar-manage-group")
    expect(await within(manage).findByRole("link", { current: "page" })).toHaveTextContent("Trash")
    expect(within(manage).getByRole("button", { name: "Group" })).toHaveAttribute(
      "aria-expanded",
      "true"
    )
    await user.click(screen.getByRole("button", { name: "Catalog" }))
    expect(JSON.parse(window.localStorage.getItem("inventario-sidebar-open-sections")!)).toEqual({
      catalog: true,
      group: false,
    })
  })

  it("names group settings apart from personal preferences", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    const user = userEvent.setup()
    renderSidebar("/groups/g1/settings")
    const manage = await screen.findByTestId("sidebar-manage-group")
    const settings = await within(manage).findByRole("link", { current: "page" })
    expect(settings).toHaveTextContent("Group settings")
    expect(settings).toHaveAttribute("href", "/groups/g1/settings")
    const personal = screen.getByTestId("sidebar-personal-group")
    expect(within(personal).getByRole("link", { name: "Preferences" })).toHaveAttribute(
      "href",
      "/settings?g=household"
    )
    // The user menu reaches both personal pages, as in the design mock.
    await user.click(screen.getByTestId("user-menu"))
    expect(await screen.findByRole("menuitem", { name: "Preferences" })).toHaveAttribute(
      "href",
      "/settings?g=household"
    )
    expect(screen.getByRole("menuitem", { name: "Profile" })).toHaveAttribute(
      "href",
      "/profile?g=household"
    )
  })

  it("folds with motion only when the member toggles a section", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    window.localStorage.setItem(
      "inventario-sidebar-open-sections",
      JSON.stringify({ catalog: true, group: false })
    )
    const user = userEvent.setup()
    renderSidebar("/g/household")
    const catalog = await screen.findByTestId("sidebar-catalog-group")
    const manage = screen.getByTestId("sidebar-manage-group")
    const content = (section: HTMLElement) =>
      section.querySelector<HTMLElement>('[data-slot="collapsible-content"]')!
    await within(catalog).findByRole("link", { name: "Tags" })
    // Restored open, without motion.
    expect(content(catalog).className).not.toMatch(/animate-collapsible/)

    const toggle = within(manage).getByRole("button", { name: "Group" })
    await user.click(toggle)
    expect(content(manage)).toHaveAttribute("data-state", "open")
    expect(content(manage).className).toMatch(/animate-collapsible-down/)
    expect(content(manage).className).toMatch(/overflow-hidden/)

    await user.click(toggle)
    expect(content(manage).className).toMatch(/animate-collapsible-up/)
    // The rail opens the folded section at once.
    await user.keyboard("{Control>}b{/Control}")
    expect(content(manage)).toHaveAttribute("data-state", "open")
    expect(content(manage).className).not.toMatch(/animate-collapsible|overflow-hidden/)
  })

  it("lists every row in the collapsed rail", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    renderSidebar("/g/household", { collapsed: true })
    const catalog = await screen.findByTestId("sidebar-catalog-group")
    expect(await within(catalog).findByRole("link", { name: "Tags" })).toBeInTheDocument()
    expect(
      within(screen.getByTestId("sidebar-manage-group")).getByRole("link", { name: "Trash" })
    ).toBeInTheDocument()
  })

  it("has no axe violations with a folded and an open section", async () => {
    server.use(...authHandlers.signedIn(), ...groupHandlers.list())
    renderSidebar("/g/household/tags")
    const catalog = await screen.findByTestId("sidebar-catalog-group")
    await within(catalog).findByRole("link", { current: "page" })
    // The sidebar renders without the page around it, so the landmark rule
    // has nothing to check here.
    expect(await axe(document.body, { rules: { region: { enabled: false } } })).toHaveNoViolations()
  })
})
