import { beforeEach, describe, expect, it, vi } from "vitest"
import { http as msw, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

// These assert the wrapper picked the typed-code copy rather than the generic
// fallback, so they need `toast.error` to be its own spy. test/setup.ts mocks
// sonner once with a separate spy per variant and clears them between tests.
import { toast } from "sonner"

import { MembersPage } from "@/pages/groups/MembersPage"
import { AuthProvider } from "@/features/auth/AuthContext"
import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"

const api = (path: string) => `${window.location.origin}/api/v1${path}`

const groupsHandler = msw.get(api("/groups"), () =>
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

const userMeHandler = msw.get(api("/auth/me"), () =>
  HttpResponse.json({ id: "u1", email: "alex@example.com", name: "Alex" })
)

const ownerRow = {
  id: "m1",
  type: "memberships",
  attributes: {
    group_id: "g1",
    member_user_id: "u1",
    role: "owner",
    joined_at: "2026-04-01T00:00:00Z",
    user: { id: "u1", name: "Alex Doe", email: "alex@example.com" },
  },
}
const otherRow = {
  id: "m2",
  type: "memberships",
  attributes: {
    group_id: "g1",
    member_user_id: "u2-other",
    role: "user",
    joined_at: "2026-04-02T00:00:00Z",
    user: { id: "u2-other", name: "Bea Smith", email: "bea@example.com" },
  },
}

// Two-row roster: the current user is the owner, plus a second non-self
// member whose row exposes the actions dropdown (self-row is gated out
// by the page). The remove button on the non-self row is the surface we
// drive in these tests.
const twoMemberRoster = msw.get(api("/groups/g1/members"), () =>
  HttpResponse.json({ data: [ownerRow, otherRow] })
)

const invitesEmpty = msw.get(api("/groups/g1/invites"), () => HttpResponse.json({ data: [] }))

function renderMembers() {
  setAccessToken("good-token")
  return renderWithProviders({
    initialPath: "/g/household/members",
    routes: (
      <Route
        path="/g/:groupSlug/members"
        element={
          <AuthProvider>
            <GroupProvider>
              <ConfirmProvider>
                <MembersPage />
              </ConfirmProvider>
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
  ;(toast.error as ReturnType<typeof vi.fn>).mockClear()
  Object.defineProperty(navigator, "clipboard", {
    configurable: true,
    value: { writeText: vi.fn().mockResolvedValue(undefined) },
  })
})

// #1652: the row-level dropdown disables the remove button when
// isLastOwner, but a stale membership snapshot (loading flicker, role
// drift, or a sysadmin-side change committed mid-render) can let a
// click through. Both invariants ship distinct toast copy so the user
// gets an actionable remediation rather than a generic "Couldn't load"
// message that buries the actual cause.

describe("<MembersPage /> typed error toasts (#1652)", () => {
  it("surfaces the lastOwner copy when DELETE returns group.last_owner", async () => {
    server.use(
      groupsHandler,
      userMeHandler,
      twoMemberRoster,
      invitesEmpty,
      msw.delete(api("/groups/g1/members/u2-other"), () =>
        HttpResponse.json(
          { errors: [{ code: "group.last_owner", detail: "sole owner" }] },
          { status: 422 }
        )
      )
    )
    const user = userEvent.setup()
    renderMembers()
    await waitFor(() => expect(screen.getByTestId("members-list")).toBeInTheDocument())
    await user.click(screen.getByTestId("member-actions-u2-other"))
    await user.click(await screen.findByTestId("remove-member-btn-u2-other"))
    await user.click(await screen.findByTestId("confirm-accept"))

    await waitFor(() => expect(toast.error).toHaveBeenCalledTimes(1))
    // The toast carries the localized "last owner" copy (i18n
    // members:errors.lastOwner), not the generic fallback. We match on
    // the leading words so harmless copy tweaks don't force a test
    // update — the assertion's point is that we landed on the typed
    // branch and not on `parseServerError`'s "Couldn't load".
    expect((toast.error as ReturnType<typeof vi.fn>).mock.calls[0][0]).toMatch(/last owner/i)
  })

  it("surfaces the lastMember copy when DELETE returns group.last_member", async () => {
    server.use(
      groupsHandler,
      userMeHandler,
      twoMemberRoster,
      invitesEmpty,
      msw.delete(api("/groups/g1/members/u2-other"), () =>
        HttpResponse.json(
          { errors: [{ code: "group.last_member", detail: "leaves zero members" }] },
          { status: 422 }
        )
      )
    )
    const user = userEvent.setup()
    renderMembers()
    await waitFor(() => expect(screen.getByTestId("members-list")).toBeInTheDocument())
    await user.click(screen.getByTestId("member-actions-u2-other"))
    await user.click(await screen.findByTestId("remove-member-btn-u2-other"))
    await user.click(await screen.findByTestId("confirm-accept"))

    await waitFor(() => expect(toast.error).toHaveBeenCalledTimes(1))
    // members:errors.lastMember — "delete the group instead" is the
    // actionable hint the user actually needs.
    expect((toast.error as ReturnType<typeof vi.fn>).mock.calls[0][0]).toMatch(
      /delete the group instead/i
    )
  })

  it("falls back to the generic parseServerError copy for an unrelated 422", async () => {
    server.use(
      groupsHandler,
      userMeHandler,
      twoMemberRoster,
      invitesEmpty,
      msw.delete(api("/groups/g1/members/u2-other"), () =>
        HttpResponse.json(
          { errors: [{ code: "validation_error", detail: "something else" }] },
          { status: 422 }
        )
      )
    )
    const user = userEvent.setup()
    renderMembers()
    await waitFor(() => expect(screen.getByTestId("members-list")).toBeInTheDocument())
    await user.click(screen.getByTestId("member-actions-u2-other"))
    await user.click(await screen.findByTestId("remove-member-btn-u2-other"))
    await user.click(await screen.findByTestId("confirm-accept"))

    await waitFor(() => expect(toast.error).toHaveBeenCalledTimes(1))
    // The typed-code map didn't match → parseServerError won. Assert
    // we didn't accidentally render either typed copy (otherwise the
    // map fallthrough is broken).
    const msg = (toast.error as ReturnType<typeof vi.fn>).mock.calls[0][0] as string
    expect(msg).not.toMatch(/last owner/i)
    expect(msg).not.toMatch(/delete the group instead/i)
  })

  it("surfaces the lastOwner copy when PATCH role-change returns group.last_owner", async () => {
    // handleRoleChange shares the same typed-code map as handleRemove, so a
    // failed demotion that trips ErrLastOwner (e.g. the owner picks "User"
    // from another owner's role dropdown via a stale snapshot) must also
    // surface the actionable copy. Reuse the same two-row roster; drive the
    // second row's inline role select rather than the remove menu item.
    server.use(
      groupsHandler,
      userMeHandler,
      twoMemberRoster,
      invitesEmpty,
      msw.patch(api("/groups/g1/members/u2-other"), () =>
        HttpResponse.json(
          { errors: [{ code: "group.last_owner", detail: "sole owner" }] },
          { status: 422 }
        )
      )
    )
    const user = userEvent.setup()
    renderMembers()
    await waitFor(() => expect(screen.getByTestId("members-list")).toBeInTheDocument())
    // The role-change controls live inside the same actions dropdown the
    // remove tests open; the dropdown also lists the role tier menu items.
    await user.click(screen.getByTestId("member-actions-u2-other"))
    // Bea is currently "user"; clicking the "admin" item submits the PATCH
    // (any role other than the current one would do — admin is unambiguous).
    await user.click(await screen.findByTestId("member-role-u2-other-admin"))

    await waitFor(() => expect(toast.error).toHaveBeenCalledTimes(1))
    expect((toast.error as ReturnType<typeof vi.fn>).mock.calls[0][0]).toMatch(/last owner/i)
  })
})

// The page offers an admin neither the owner role nor a menu on an owner's
// row, so these answers arrive when a role changed after the page loaded.
describe("<MembersPage /> refusals by the caller's role", () => {
  it("says that an owner has to do it and reads the members again when PATCH returns group.owner_required", async () => {
    let refused = false
    const nowAdmin = { ...ownerRow, attributes: { ...ownerRow.attributes, role: "admin" } }
    server.use(
      groupsHandler,
      userMeHandler,
      msw.get(api("/groups/g1/members"), () =>
        HttpResponse.json({ data: [refused ? nowAdmin : ownerRow, otherRow] })
      ),
      invitesEmpty,
      msw.patch(api("/groups/g1/members/u2-other"), () => {
        refused = true
        return HttpResponse.json(
          { errors: [{ code: "group.owner_required", status: "Forbidden" }] },
          { status: 403 }
        )
      })
    )
    const user = userEvent.setup()
    renderMembers()
    await user.click(await screen.findByTestId("member-actions-u2-other"))
    await user.click(await screen.findByTestId("member-role-u2-other-owner"))

    await waitFor(() => expect(toast.error).toHaveBeenCalledTimes(1))
    expect((toast.error as ReturnType<typeof vi.fn>).mock.calls[0][0]).toMatch(/only an owner can/i)
    await waitFor(() => expect(screen.getByTestId("member-row-u1")).toHaveTextContent(/admin/i))
  })

  it.each([
    [
      "group.admin_required",
      () =>
        HttpResponse.json(
          { errors: [{ code: "group.admin_required", status: "Forbidden" }] },
          { status: 403 }
        ),
    ],
    [
      "a 403 without a code",
      () => new HttpResponse("Group admin access required\n", { status: 403 }),
    ],
  ])("says that the caller is no longer an admin when DELETE returns %s", async (_name, answer) => {
    server.use(
      groupsHandler,
      userMeHandler,
      twoMemberRoster,
      invitesEmpty,
      msw.delete(api("/groups/g1/members/u2-other"), answer)
    )
    const user = userEvent.setup()
    renderMembers()
    await user.click(await screen.findByTestId("member-actions-u2-other"))
    await user.click(await screen.findByTestId("remove-member-btn-u2-other"))
    await user.click(await screen.findByTestId("confirm-accept"))

    await waitFor(() => expect(toast.error).toHaveBeenCalledTimes(1))
    expect((toast.error as ReturnType<typeof vi.fn>).mock.calls[0][0]).toMatch(
      /no longer an administrator/i
    )
  })

  it("says that the person has left and reads the members again when DELETE returns group.member_not_found", async () => {
    let gone = false
    server.use(
      groupsHandler,
      userMeHandler,
      msw.get(api("/groups/g1/members"), () =>
        HttpResponse.json({ data: gone ? [ownerRow] : [ownerRow, otherRow] })
      ),
      invitesEmpty,
      msw.delete(api("/groups/g1/members/u2-other"), () => {
        gone = true
        return HttpResponse.json(
          { errors: [{ code: "group.member_not_found", status: "Not Found" }] },
          { status: 404 }
        )
      })
    )
    const user = userEvent.setup()
    renderMembers()
    await user.click(await screen.findByTestId("member-actions-u2-other"))
    await user.click(await screen.findByTestId("remove-member-btn-u2-other"))
    await user.click(await screen.findByTestId("confirm-accept"))

    await waitFor(() => expect(toast.error).toHaveBeenCalledTimes(1))
    expect((toast.error as ReturnType<typeof vi.fn>).mock.calls[0][0]).toMatch(
      /no longer a member/i
    )
    await waitFor(() => expect(screen.queryByText("Bea Smith")).not.toBeInTheDocument())
  })
})
