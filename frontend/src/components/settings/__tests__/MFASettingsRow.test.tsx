import { beforeEach, describe, expect, it } from "vitest"
import { http as msw, HttpResponse } from "msw"
import { screen, waitFor } from "@testing-library/react"

import { MFASettingsRow } from "@/components/settings/MFASettingsRow"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"
import { apiUrl } from "@/test/handlers"
import { __resetHttpForTests } from "@/lib/http"
import enSettings from "@/i18n/locales/en/settings.json"

function renderRow(state: "active" | "none", backupCodesRemaining: number) {
  server.use(
    msw.get(apiUrl("/auth/mfa/status"), () =>
      HttpResponse.json({ state, backup_codes_remaining: backupCodesRemaining })
    )
  )
  return renderWithProviders({ children: <MFASettingsRow /> })
}

async function waitForState(state: string) {
  await waitFor(() =>
    expect(screen.getByTestId("privacy-mfa-row")).toHaveAttribute("data-mfa-state", state)
  )
}

beforeEach(() => {
  window.localStorage.clear()
  __resetHttpForTests()
})

// Setup issues 10 backup codes (services.MFABackupCodeCount). The row warns
// when 3 or fewer are left, not after the first one is used.
describe("<MFASettingsRow /> backup codes", () => {
  it.each([10, 9, 4])("does not warn with %i codes left", async (left) => {
    renderRow("active", left)
    await waitForState("active")
    expect(screen.queryByTestId("privacy-mfa-backup-warning")).not.toBeInTheDocument()
  })

  it.each([
    [3, "Only 3 backup codes left."],
    [1, "Only 1 backup code left."],
    [0, enSettings.privacy.mfa.backupCodesNone],
  ])("warns with %i codes left", async (left, text) => {
    renderRow("active", left)
    await waitForState("active")
    expect(screen.getByTestId("privacy-mfa-backup-warning")).toHaveTextContent(text)
  })

  it("does not warn while two-factor authentication is off", async () => {
    renderRow("none", 0)
    await waitForState("inactive")
    expect(screen.queryByTestId("privacy-mfa-backup-warning")).not.toBeInTheDocument()
  })

  it("says how to get new codes, and not that they can be regenerated", async () => {
    renderRow("active", 10)
    await waitForState("active")
    const row = screen.getByTestId("privacy-mfa-row")
    expect(row).toHaveTextContent(enSettings.privacy.mfa.descriptionActive)
    expect(row).toHaveTextContent(/disable it and set it up again/)
    expect(row).not.toHaveTextContent(/regenerat/i)
  })
})
