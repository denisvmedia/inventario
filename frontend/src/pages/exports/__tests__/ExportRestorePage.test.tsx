import { screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"
import { http, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from "vitest"

import { GroupProvider } from "@/features/group/GroupContext"
import { initI18n } from "@/i18n"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { ExportRestorePage } from "@/pages/exports/ExportRestorePage"
import { exportHandlers, groupHandlers } from "@/test/handlers"
import { apiUrl } from "@/test/handlers"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"

const SLUG = "household"
const EXPORT_ID = "e1"

beforeAll(async () => {
  await initI18n({ lng: "en" })
})

afterEach(() => {
  vi.useRealTimers()
})

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
  setAccessToken("good-token")
  server.use(
    ...groupHandlers.list([{ id: "g1", slug: SLUG, name: "Household" }]),
    ...exportHandlers.detail(SLUG, exportHandlers.exportFixture({ id: EXPORT_ID }))
  )
})

function renderPage() {
  return renderWithProviders({
    initialPath: `/g/${SLUG}/exports/${EXPORT_ID}/restore`,
    routes: (
      <Route
        path="/g/:groupSlug/exports/:id/restore"
        element={
          <GroupProvider>
            <main>
              <ExportRestorePage />
            </main>
          </GroupProvider>
        }
      />
    ),
  })
}

describe("<ExportRestorePage />", () => {
  it("renders the strategy radios with merge_add as the default", async () => {
    renderPage()
    expect(await screen.findByTestId("restore-strategy-merge_add")).toBeVisible()
    // Radix RadioGroup renders a button[role=radio]; check the checked
    // state via aria-checked rather than the legacy <input> form control.
    const merge = within(screen.getByTestId("restore-strategy-merge_add")).getByRole("radio")
    expect(merge).toHaveAttribute("aria-checked", "true")
  })

  it("marks the description required without invalidating it before it is typed (#3323)", async () => {
    renderPage()
    const description = await screen.findByTestId("restore-description")
    expect(description).toBeRequired()
    // No native constraint: Safari tells VoiceOver an empty `required`
    // field holds invalid data as soon as the page opens.
    expect(description).not.toHaveAttribute("required")
    expect(description).toBeValid()
    expect(screen.getByTestId("restore-submit")).toBeDisabled()
  })

  it("shows risk pills next to each strategy", async () => {
    renderPage()
    const merge = await screen.findByTestId("restore-strategy-merge_add")
    expect(merge).toHaveTextContent("Safe")
    expect(screen.getByTestId("restore-strategy-merge_update")).toHaveTextContent("Moderate risk")
    expect(screen.getByTestId("restore-strategy-full_replace")).toHaveTextContent("Destructive")
  })

  it("warns when full_replace is picked WITHOUT dry-run", async () => {
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("restore-form")
    await user.click(screen.getByTestId("restore-strategy-full_replace"))
    // dry-run defaults to true; warning is suppressed
    expect(screen.queryByTestId("restore-destructive-warning")).not.toBeInTheDocument()
    await user.click(screen.getByTestId("restore-dry-run"))
    expect(screen.getByTestId("restore-destructive-warning")).toBeVisible()
  })

  it("submits the chosen options to the BE", async () => {
    let captured: unknown = null
    server.use(
      http.post(apiUrl(`/g/${SLUG}/exports/${EXPORT_ID}/restores`), async ({ request }) => {
        captured = await request.json()
        return HttpResponse.json(
          {
            data: {
              id: "r1",
              type: "restores",
              attributes: { status: "pending", description: "" },
            },
          },
          { status: 201 }
        )
      })
    )
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("restore-form")
    // Description is required (BE: jsonapi/restore_operations.go enforces
    // Required + Length 1..500). Fill it so the submit button enables.
    await user.type(screen.getByTestId("restore-description"), "smoke restore")
    await user.click(screen.getByTestId("restore-submit"))
    await waitFor(() =>
      expect(captured).toMatchObject({
        data: {
          type: "restores",
          attributes: {
            description: "smoke restore",
          },
        },
      })
    )
    expect(
      (captured as { data: { attributes: { options: unknown } } }).data.attributes.options
    ).toEqual({ strategy: "merge_add", dry_run: true })
  })

  it("is axe-clean", async () => {
    const { baseElement } = renderPage()
    await screen.findByTestId("restore-form")
    const results = await axe(baseElement)
    expect(results).toHaveNoViolations()
  })

  describe("an uploaded backup (#3394)", () => {
    const pendingImport = exportHandlers.exportFixture({
      id: EXPORT_ID,
      type: "imported",
      imported: true,
      status: "pending",
      completed_date: undefined,
    })

    it("waits while the file is checked and keeps the submit disabled", async () => {
      server.use(...exportHandlers.detail(SLUG, pendingImport))
      const user = userEvent.setup()
      renderPage()

      const waiting = await screen.findByTestId("restore-waiting")
      expect(waiting).toHaveAttribute("role", "status")
      expect(waiting).toHaveTextContent("Checking the backup file")
      // The options can be filled in while the check runs.
      expect(screen.getByTestId("restore-strategy-merge_add")).toBeVisible()
      await user.type(screen.getByTestId("restore-description"), "first restore")
      const submit = screen.getByTestId("restore-submit")
      expect(submit).toBeDisabled()
      expect(submit).toHaveAccessibleDescription(/start the restore when the check is done/)
    })

    it("enables the submit and announces it once the check completes", async () => {
      vi.useFakeTimers({ shouldAdvanceTime: true })
      server.use(
        ...exportHandlers.detailSequence(SLUG, [
          pendingImport,
          { ...pendingImport, status: "in_progress" },
          { ...pendingImport, status: "completed", completed_date: "2026-05-01T10:00:30Z" },
        ])
      )
      const user = userEvent.setup({ advanceTimers: vi.advanceTimersByTime })
      renderPage()

      await screen.findByTestId("restore-waiting")
      const live = screen.getByTestId("restore-ready-announcement")
      expect(live).toBeEmptyDOMElement()

      await vi.advanceTimersByTimeAsync(2_000)
      await vi.advanceTimersByTimeAsync(2_000)
      await waitFor(() => expect(screen.queryByTestId("restore-waiting")).not.toBeInTheDocument())
      expect(live).toHaveTextContent("The backup is ready. You can start the restore.")

      await user.type(screen.getByTestId("restore-description"), "first restore")
      expect(screen.getByTestId("restore-submit")).toBeEnabled()
    })

    it("shows the failed check and its reason instead of the options", async () => {
      server.use(
        ...exportHandlers.detail(SLUG, {
          ...pendingImport,
          status: "failed",
          error_message: "failed to parse backup metadata: signature verification failed",
        })
      )
      renderPage()

      const failed = await screen.findByTestId("restore-check-failed")
      expect(failed).toHaveTextContent("The file did not pass the check")
      expect(screen.getByTestId("restore-check-failed-reason")).toHaveTextContent(
        "signature verification failed"
      )
      expect(screen.queryByTestId("restore-form")).not.toBeInTheDocument()
      expect(screen.queryByTestId("restore-submit")).not.toBeInTheDocument()
      expect(screen.getByTestId("restore-import-again")).toHaveAttribute(
        "href",
        `/g/${SLUG}/exports/import`
      )
      expect(screen.getByTestId("restore-back-to-list")).toHaveAttribute(
        "href",
        `/g/${SLUG}/exports`
      )
    })

    it("offers the restore at once when the file is already checked", async () => {
      server.use(
        ...exportHandlers.detail(SLUG, {
          ...pendingImport,
          status: "completed",
          completed_date: "2026-05-01T10:00:30Z",
        })
      )
      const user = userEvent.setup()
      renderPage()

      await screen.findByTestId("restore-form")
      expect(screen.queryByTestId("restore-waiting")).not.toBeInTheDocument()
      await user.type(screen.getByTestId("restore-description"), "first restore")
      expect(screen.getByTestId("restore-submit")).toBeEnabled()
      expect(screen.getByTestId("restore-ready-announcement")).toBeEmptyDOMElement()
    })

    it("is axe-clean while waiting and after a failed check", async () => {
      server.use(...exportHandlers.detail(SLUG, pendingImport))
      const waiting = renderPage()
      await screen.findByTestId("restore-waiting")
      expect(await axe(waiting.baseElement)).toHaveNoViolations()
      waiting.unmount()

      server.use(
        ...exportHandlers.detail(SLUG, {
          ...pendingImport,
          status: "failed",
          error_message: "bad signature",
        })
      )
      const failed = renderPage()
      await screen.findByTestId("restore-check-failed")
      expect(await axe(failed.baseElement)).toHaveNoViolations()
    })
  })
})
