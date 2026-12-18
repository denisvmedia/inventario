import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { http as msw, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"

import { ProfilePage } from "@/pages/ProfilePage"
import { AuthProvider } from "@/features/auth/AuthContext"
import { GroupProvider } from "@/features/group/GroupContext"
import { stubImageLoading } from "@/test/image"
import { renderWithProviders } from "@/test/render"
import { commodityHandlers, featureFlagHandlers } from "@/test/handlers"
import { server } from "@/test/server"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"

const api = (path: string) => `${window.location.origin}/api/v1${path}`

function renderProfile(initialPath = "/profile") {
  setAccessToken("good-token")
  return renderWithProviders({
    initialPath,
    routes: (
      <Route
        path="/profile"
        element={
          <AuthProvider>
            <GroupProvider>
              <ProfilePage />
            </GroupProvider>
          </AuthProvider>
        }
      />
    ),
  })
}

// Stub the counts + values endpoints used by `useDashboardData` so the
// 4-stat snapshot tile renders concrete numbers instead of the still-loading
// dash placeholder. The values payload mirrors the real BE shape
// (`data.attributes.global_total` + per-location/area breakdown lists with
// `{id,name,value}`) so the stub doesn't accidentally mask a contract
// regression. `counts` gives the server's item counts, `values` overrides
// the value attributes (counts included).
function mockDashboardEndpoints(
  slug: string,
  counts: Parameters<typeof commodityHandlers.counts>[1] = {},
  values: Record<string, unknown> = {}
) {
  return [
    ...commodityHandlers.counts(slug, counts),
    msw.get(api(`/g/${slug}/commodities/values`), () =>
      HttpResponse.json({
        data: {
          attributes: {
            global_total: 0,
            location_totals: [],
            area_totals: [],
            ...values,
          },
        },
      })
    ),
  ]
}

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
})

describe("<ProfilePage />", () => {
  it("renders the user's name, email, and member-since", async () => {
    server.use(
      msw.get(api("/auth/me"), () =>
        HttpResponse.json({
          id: "u1",
          email: "alex@example.com",
          name: "Alex Johnson",
          created_at: "2024-01-15T10:00:00Z",
          default_group_id: "g1",
        })
      ),
      msw.get(api("/groups"), () =>
        HttpResponse.json({
          data: [
            {
              id: "g1",
              type: "groups",
              attributes: { id: "g1", slug: "household", name: "Household" },
            },
          ],
        })
      )
    )
    renderProfile()
    await waitFor(() =>
      expect(screen.getByTestId("profile-name")).toHaveTextContent("Alex Johnson")
    )
    expect(screen.getByTestId("profile-email")).toHaveTextContent("alex@example.com")
    expect(screen.getByTestId("profile-default-group")).toHaveTextContent("Household")
    // The mock surface (UserProfileView) shows email exactly once — under
    // the name. Guard against the duplicate `Mail` row that lived in the
    // meta strip until #1615 alongside Building2 + member-since.
    expect(screen.getAllByText("alex@example.com")).toHaveLength(1)
  })

  it("falls back to 'no group set' when default_group_id is unset", async () => {
    server.use(
      msw.get(api("/auth/me"), () =>
        HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
      ),
      msw.get(api("/groups"), () => HttpResponse.json({ data: [] }))
    )
    renderProfile()
    await waitFor(() =>
      expect(screen.getByTestId("profile-default-group")).toHaveTextContent(/no default group/i)
    )
  })

  it("links to /profile/edit and /plans when plans are on", async () => {
    server.use(
      ...featureFlagHandlers.set({ plans: true }),
      msw.get(api("/auth/me"), () =>
        HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
      ),
      msw.get(api("/groups"), () => HttpResponse.json({ data: [] }))
    )
    renderProfile()
    await waitFor(() => expect(screen.getByTestId("profile-edit-link")).toBeInTheDocument())
    expect(screen.getByTestId("profile-edit-link")).toHaveAttribute("href", "/profile/edit")
    expect(await screen.findByTestId("profile-upgrade-link")).toHaveAttribute("href", "/plans")
    expect(screen.getByTestId("profile-plan-badge")).toHaveTextContent("Free plan")
  })

  // #1389: the plans feature is frozen; with the deployment flag off (the
  // default) the profile shows no plan badge and no Upgrade link.
  it("hides the plan badge and the Upgrade link when plans are off", async () => {
    server.use(
      ...featureFlagHandlers.set({ plans: false }),
      msw.get(api("/auth/me"), () =>
        HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
      ),
      msw.get(api("/groups"), () => HttpResponse.json({ data: [] }))
    )
    const { queryClient } = renderProfile()
    await waitFor(() => expect(screen.getByTestId("profile-edit-link")).toBeInTheDocument())
    await waitFor(() =>
      expect(queryClient.getQueryState(["feature-flags"])?.status).toBe("success")
    )
    expect(screen.queryByTestId("profile-upgrade-link")).not.toBeInTheDocument()
    expect(screen.queryByTestId("profile-plan-badge")).not.toBeInTheDocument()
    expect(screen.queryByText("Free plan")).not.toBeInTheDocument()
  })

  it("has no axe violations", async () => {
    server.use(
      msw.get(api("/auth/me"), () =>
        HttpResponse.json({
          id: "u1",
          email: "alex@example.com",
          name: "Alex Johnson",
          created_at: "2024-01-15T10:00:00Z",
        })
      ),
      msw.get(api("/groups"), () => HttpResponse.json({ data: [] }))
    )
    const { container } = renderProfile()
    // Wait for the heading to populate — axe flags an empty h1, and the
    // h1 mounts before /auth/me resolves so a bare in-document check
    // races the empty-heading window.
    await waitFor(() =>
      expect(screen.getByTestId("profile-name")).toHaveTextContent("Alex Johnson")
    )
    expect(await axe(container)).toHaveNoViolations()
  })

  it("renders the initials avatar from the user's name", async () => {
    server.use(
      msw.get(api("/auth/me"), () =>
        HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex Johnson" })
      ),
      msw.get(api("/groups"), () => HttpResponse.json({ data: [] }))
    )
    renderProfile()
    // The avatar is rendered as a presentational `aria-hidden="true"` tile
    // (the heading carries the accessible name). Look it up via the inner
    // text content so this test exercises the actual rendering path the
    // user sees, not just the API contract.
    await waitFor(() => {
      const card = screen.getByTestId("profile-page")
      expect(within(card).getByText("AJ")).toBeInTheDocument()
    })
  })

  describe("profile photo (#1382)", () => {
    afterEach(() => {
      vi.unstubAllGlobals()
    })

    it("shows the photo in place of the initials", async () => {
      stubImageLoading()
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({
            id: "u1",
            email: "alex@example.com",
            name: "Alex Johnson",
            avatar_url: "/api/v1/avatars/u1?sig=a",
          })
        ),
        msw.get(api("/groups"), () => HttpResponse.json({ data: [] }))
      )
      renderProfile()
      const avatar = await screen.findByTestId("profile-avatar")
      await waitFor(() =>
        expect(within(avatar).getByTestId("user-avatar-image")).toHaveAttribute(
          "src",
          "/api/v1/avatars/u1?sig=a"
        )
      )
      expect(within(avatar).queryByText("AJ")).not.toBeInTheDocument()
      // No coming-soon stub competes with the real control.
      expect(screen.queryByTestId("coming-soon-banner-profilePhoto")).not.toBeInTheDocument()
    })

    it("opens the file picker from the camera overlay", async () => {
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex Johnson" })
        ),
        msw.get(api("/groups"), () => HttpResponse.json({ data: [] }))
      )
      const user = userEvent.setup()
      renderProfile()
      const input = (await screen.findByTestId("profile-avatar-input")) as HTMLInputElement
      expect(input).toHaveAttribute("type", "file")
      expect(input).toHaveAttribute("accept", "image/jpeg,image/png,image/webp")
      const click = vi.spyOn(input, "click")

      await user.click(screen.getByRole("button", { name: "Upload photo" }))
      expect(click).toHaveBeenCalledTimes(1)
    })
  })

  it("renders the 4-up stat snapshot grid", async () => {
    server.use(
      msw.get(api("/auth/me"), () =>
        HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
      ),
      msw.get(api("/groups"), () => HttpResponse.json({ data: [] }))
    )
    renderProfile()
    await waitFor(() => expect(screen.getByTestId("profile-stats")).toBeInTheDocument())
    expect(screen.getByTestId("profile-stat-items")).toBeInTheDocument()
    expect(screen.getByTestId("profile-stat-covered-warranties")).toBeInTheDocument()
    expect(screen.getByTestId("profile-stat-expiring-warranties")).toBeInTheDocument()
    expect(screen.getByTestId("profile-stat-est-value")).toBeInTheDocument()
  })

  describe("Groups tab", () => {
    it("renders the empty state when the user has no groups", async () => {
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
        ),
        msw.get(api("/groups"), () => HttpResponse.json({ data: [] }))
      )
      renderProfile()
      await waitFor(() => expect(screen.getByTestId("profile-groups-empty")).toBeInTheDocument())
      expect(screen.queryByTestId("profile-groups-list")).not.toBeInTheDocument()
    })

    it("renders the error state when /groups fails on first load", async () => {
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
        ),
        msw.get(api("/groups"), () => new HttpResponse(null, { status: 500 }))
      )
      renderProfile()
      // The error tile must surface — without an explicit error branch the
      // tab would pin the loading skeleton forever, because React Query
      // keeps `data` undefined when the first fetch errors.
      await waitFor(() => expect(screen.getByTestId("profile-groups-error")).toBeInTheDocument())
      expect(screen.queryByTestId("profile-groups-loading")).not.toBeInTheDocument()
      expect(screen.queryByTestId("profile-groups-empty")).not.toBeInTheDocument()
    })

    it("renders a single group tile with the user's role", async () => {
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
        ),
        msw.get(api("/groups"), () =>
          HttpResponse.json({
            data: [
              {
                id: "g1",
                type: "groups",
                attributes: {
                  id: "g1",
                  slug: "household",
                  name: "Household",
                  members_count: 3,
                  current_user_role: "owner",
                },
              },
            ],
          })
        )
      )
      renderProfile()
      await waitFor(() => {
        const tiles = screen.getAllByTestId("profile-group-tile")
        expect(tiles).toHaveLength(1)
      })
      const tile = screen.getByTestId("profile-group-tile")
      expect(within(tile).getByTestId("profile-group-tile-name")).toHaveTextContent("Household")
      expect(within(tile).getByTestId("profile-group-tile-role")).toHaveTextContent(/Owner/i)
      expect(tile).toHaveAttribute("href", "/g/household")
      expect(tile).toHaveAttribute("data-group-slug", "household")
    })

    it("renders multiple group tiles with their own role badges", async () => {
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
        ),
        msw.get(api("/groups"), () =>
          HttpResponse.json({
            data: [
              {
                id: "g1",
                type: "groups",
                attributes: {
                  id: "g1",
                  slug: "household",
                  name: "Household",
                  members_count: 3,
                  current_user_role: "owner",
                },
              },
              {
                id: "g2",
                type: "groups",
                attributes: {
                  id: "g2",
                  slug: "family",
                  name: "Family",
                  members_count: 5,
                  current_user_role: "user",
                },
              },
              {
                id: "g3",
                type: "groups",
                attributes: {
                  id: "g3",
                  slug: "office",
                  name: "Office",
                  members_count: 12,
                  current_user_role: "admin",
                },
              },
            ],
          })
        )
      )
      renderProfile()
      await waitFor(() => {
        const tiles = screen.getAllByTestId("profile-group-tile")
        expect(tiles).toHaveLength(3)
      })
      const tiles = screen.getAllByTestId("profile-group-tile")
      const roles = tiles.map((tile) =>
        tile.querySelector('[data-testid="profile-group-tile-role"]')?.getAttribute("data-role")
      )
      expect(roles).toEqual(["owner", "user", "admin"])
      // The names the Members page and the role picker use.
      expect(
        tiles.map((tile) => within(tile).getByTestId("profile-group-tile-role").textContent)
      ).toEqual(["Owner", "User", "Administrator"])
      // Each tile is a Link → /g/{slug} so cmd/ctrl-click still works.
      expect(tiles[0]).toHaveAttribute("href", "/g/household")
      expect(tiles[1]).toHaveAttribute("href", "/g/family")
      expect(tiles[2]).toHaveAttribute("href", "/g/office")
    })

    it("renders a +N overflow row when groups exceed the tile cap", async () => {
      const groups = Array.from({ length: 9 }, (_, i) => ({
        id: `g${i}`,
        type: "groups",
        attributes: {
          id: `g${i}`,
          slug: `group-${i}`,
          name: `Group ${i}`,
          members_count: 1,
          current_user_role: "user",
        },
      }))
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
        ),
        msw.get(api("/groups"), () => HttpResponse.json({ data: groups }))
      )
      renderProfile()
      await waitFor(() => {
        expect(screen.getAllByTestId("profile-group-tile")).toHaveLength(6)
      })
      // 9 total - 6 visible = 3 overflow.
      expect(screen.getByTestId("profile-groups-overflow")).toHaveTextContent(/\+3/)
    })
  })

  describe("Activity tab", () => {
    it("renders the empty state and switches in via the tab control", async () => {
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
        ),
        msw.get(api("/groups"), () => HttpResponse.json({ data: [] }))
      )
      renderProfile()
      await waitFor(() => expect(screen.getByTestId("profile-tab-activity")).toBeInTheDocument())
      const user = userEvent.setup()
      await user.click(screen.getByTestId("profile-tab-activity"))
      await waitFor(() => expect(screen.getByTestId("profile-activity-empty")).toBeInTheDocument())
    })
  })

  describe("Stat snapshot", () => {
    it("renders item count and est. value once the active group resolves", async () => {
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({
            id: "u1",
            email: "alex@example.com",
            name: "Alex",
            default_group_id: "g1",
          })
        ),
        msw.get(api("/groups"), () =>
          HttpResponse.json({
            data: [
              {
                id: "g1",
                type: "groups",
                attributes: {
                  id: "g1",
                  slug: "household",
                  name: "Household",
                  group_currency: "USD",
                  members_count: 1,
                  current_user_role: "owner",
                },
              },
            ],
          })
        ),
        ...mockDashboardEndpoints("household")
      )
      renderProfile("/profile?g=household")
      await waitFor(() => {
        expect(screen.getByTestId("profile-stat-items-value")).toHaveTextContent("0")
      })
      // Nothing to value yet reads as "—", not as $0 (#3303).
      expect(screen.getByTestId("profile-stat-est-value-value")).toHaveTextContent("—")
      expect(screen.getByTestId("profile-stat-est-value-note")).toHaveTextContent(
        "No items in use to value yet"
      )
      expect(screen.queryByTestId("profile-value-note")).toBeNull()
    })

    // #3303: Profile says what Reports says about the estimated value.
    it("names the drafts and inactive items the value leaves out, like Reports", async () => {
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({ id: "u1", email: "alex@example.com", default_group_id: "g1" })
        ),
        msw.get(api("/groups"), () =>
          HttpResponse.json({
            data: [
              {
                id: "g1",
                type: "groups",
                attributes: {
                  id: "g1",
                  slug: "household",
                  name: "Household",
                  group_currency: "USD",
                },
              },
            ],
          })
        ),
        ...mockDashboardEndpoints(
          "household",
          { types: { other: 3 } },
          {
            global_total: 0,
            valued_count: 1,
            draft_count: 1,
            inactive_count: 1,
          }
        )
      )
      renderProfile("/profile?g=household")
      await waitFor(() =>
        expect(screen.getByTestId("profile-stat-items-value")).toHaveTextContent("3")
      )
      // A known zero price is a value: $0, from one item.
      expect(screen.getByTestId("profile-stat-est-value-value")).toHaveTextContent("$0")
      expect(screen.getByTestId("profile-stat-est-value-note")).toHaveTextContent(
        "Current value or purchase price of 1 item"
      )
      expect(screen.getByTestId("profile-value-note")).toHaveTextContent(
        "Not in the estimated value: 1 item to review · 1 item not in use."
      )
      expect(screen.getByRole("link", { name: "Review items" })).toHaveAttribute(
        "href",
        "/g/household/inbox?reason=item_draft"
      )
      expect(screen.getByRole("link", { name: "Show items not in use" })).toBeInTheDocument()
    })

    it("counts a warranty that ends soon as covered, like Reports (#3288)", async () => {
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({ id: "u1", email: "alex@example.com", default_group_id: "g1" })
        ),
        msw.get(api("/groups"), () =>
          HttpResponse.json({
            data: [
              {
                id: "g1",
                type: "groups",
                attributes: { id: "g1", slug: "household", name: "Household" },
              },
            ],
          })
        ),
        ...mockDashboardEndpoints("household", {
          types: { other: 4 },
          warrantyStatuses: { active: 1, expiring: 1, expired: 1, none: 1 },
        })
      )
      renderProfile("/profile?g=household")
      await waitFor(() =>
        expect(screen.getByTestId("profile-stat-covered-warranties-value")).toHaveTextContent("2")
      )
      expect(screen.getByTestId("profile-stat-covered-warranties")).toHaveTextContent(
        "Covered today"
      )
      expect(screen.getByTestId("profile-stat-expiring-warranties-value")).toHaveTextContent("1")
      expect(screen.getByTestId("profile-stat-expiring-warranties")).toHaveTextContent(
        "Expiring soon"
      )
    })

    // #3367: the whole item list stops at 100 pages of 100 items, so the
    // snapshot reads the server's counts and no item list at all.
    it("reads the figures from the server's counts, not from the item list", async () => {
      let listReads = 0
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({ id: "u1", email: "alex@example.com", default_group_id: "g1" })
        ),
        msw.get(api("/groups"), () =>
          HttpResponse.json({
            data: [
              {
                id: "g1",
                type: "groups",
                attributes: { id: "g1", slug: "household", name: "Household" },
              },
            ],
          })
        ),
        msw.get(api("/g/household/commodities"), () => {
          listReads++
          return HttpResponse.json({
            data: [
              {
                id: "c1",
                type: "commodities",
                attributes: { id: "c1", name: "Kettle", warranty_expires_at: "2099-01-01" },
              },
            ],
            meta: { commodities: 1 },
          })
        }),
        ...mockDashboardEndpoints("household", {
          types: { furniture: 10000, other: 2345 },
          warrantyStatuses: { active: 9000, expiring: 345, expired: 1000, none: 2000 },
        })
      )
      renderProfile("/profile?g=household")
      await waitFor(() =>
        expect(screen.getByTestId("profile-stat-items-value")).toHaveTextContent("12345")
      )
      expect(screen.getByTestId("profile-stat-covered-warranties-value")).toHaveTextContent("9345")
      expect(screen.getByTestId("profile-stat-expiring-warranties-value")).toHaveTextContent("345")
      expect(listReads).toBe(0)
    })

    // Repro for #1679: visiting /profile with ?g=<default> in the URL
    // (the auto-fill state that lands the moment groups resolve) must
    // surface the snapshot for that group. Before the fix the dashboard
    // fetch raced the GroupProvider's slug-mirror useEffect and 404'd
    // against the un-rewritten /commodities path, leaving the four stat
    // tiles stuck on the "—" placeholder. The MemoryRouter the test
    // harness uses doesn't mirror its history to window.location, so we
    // pin window.location.search directly to simulate the production
    // state where BrowserRouter's setSearchParams already replaced the
    // URL — that is the surface the http client's readSlugFromUrl reads.
    it("resolves the snapshot to the default group on bare /profile (#1679)", async () => {
      server.use(
        msw.get(api("/auth/me"), () =>
          HttpResponse.json({
            id: "u1",
            email: "alex@example.com",
            name: "Alex",
            default_group_id: "g1",
          })
        ),
        msw.get(api("/groups"), () =>
          HttpResponse.json({
            data: [
              {
                id: "g1",
                type: "groups",
                attributes: {
                  id: "g1",
                  slug: "household",
                  name: "Household",
                  group_currency: "USD",
                  members_count: 1,
                  current_user_role: "owner",
                },
              },
            ],
          })
        ),
        ...commodityHandlers.counts("household", { types: { other: 36 } }),
        msw.get(api("/g/household/commodities/values"), () =>
          HttpResponse.json({
            data: {
              attributes: {
                global_total: 12345.67,
                valued_count: 36,
                location_totals: [],
                area_totals: [],
              },
            },
          })
        ),
        // Regression guard for #1679: if the dashboard fetch slips past
        // the readSlugFromUrl ?g= fallback (or the GroupProvider's
        // slug-slot update lands late), the http wrapper won't rewrite
        // `/commodities` → `/g/household/commodities` and will hit the
        // un-prefixed paths. Returning 404 on the bare paths flips the
        // query to `isError`, so the items-value assertion below fails
        // loudly rather than silently masking the race.
        msw.get(api("/commodities/counts"), () => new HttpResponse(null, { status: 404 })),
        msw.get(api("/commodities/values"), () => new HttpResponse(null, { status: 404 }))
      )
      const original = window.location
      Object.defineProperty(window, "location", {
        configurable: true,
        writable: true,
        value: { ...original, pathname: "/profile", search: "?g=household" },
      })
      try {
        renderProfile("/profile?g=household")
        await waitFor(() => {
          expect(screen.getByTestId("profile-stat-items-value")).toHaveTextContent("36")
        })
        // Whole amount, as Reports shows the same total.
        expect(screen.getByTestId("profile-stat-est-value-value").textContent).toBe("$12,346")
      } finally {
        Object.defineProperty(window, "location", {
          configurable: true,
          writable: true,
          value: original,
        })
      }
    })
  })
})
