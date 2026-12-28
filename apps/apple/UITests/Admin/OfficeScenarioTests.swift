import XCTest

/// The operator half of A01. The rest of the scenario belongs to the borrowed session.
final class OfficeScenarioTests: ScenarioTestCase {
    private func openTenant(as email: String) {
        launch()
        connect(to: server)
        signIn(as: email, with: Seed.password)
        let tenant = app.buttons.matching(identifier: "tenant")
            .matching(NSPredicate(format: "label CONTAINS 'Default Tenant'")).firstMatch
        press(tenant)
        see(button("tenant-users"))
    }

    func testAnOperatorFindsTheTeammateAndSignsOut() {
        openTenant(as: "operator@backoffice.test")
        see(button("edit-tenant"))
        keepPicture("admin-tenant")
        press(button("tenant-users"))
        let field = app.searchFields["Search by name or email"].firstMatch
        type("teammate\n", into: field)
        let teammate = app.buttons.matching(identifier: "tenant-user")
            .matching(NSPredicate(format: "label CONTAINS %@", Seed.teammate)).firstMatch
        press(teammate)
        see(button("block-user"))
        keepPicture("admin-user")

        let back = app.navigationBars.buttons["BackButton"].firstMatch
        press(back)
        see(teammate)
        // The Users page can still be searching. Close that search before asking for the tenant page.
        let close = app.navigationBars.buttons["Close"].firstMatch
        if close.exists { press(close) }
        press(back)
        see(button("tenant-users"))
        if !button("account").exists { press(back) }
        press(app.segmentedControls.buttons["Failures"].firstMatch)
        see(button("discard-older"))
        keepPicture("admin-failures")
        press(button("account"))
        let role = app.descendants(matching: .any)["role"].firstMatch
        see(role)
        XCTAssertTrue(role.label.contains("Platform administrator"))
        keepPicture("admin-settings")
        scroll(to: button("sign-out"))
        press(button("sign-out"))
        press(app.alerts.buttons["Sign out"])
        see(self.field("email"))
    }

    func testSupportSeesTheTenantWithoutControlsForChangingIt() {
        openTenant(as: "support@backoffice.test")
        XCTAssertFalse(button("new-tenant").exists)
        XCTAssertFalse(button("edit-tenant").exists)
        XCTAssertFalse(button("Delete tenant").exists)
        XCTAssertFalse(button("Suspend tenant").exists)
        press(button("tenant-recognition"))
        see(app.descendants(matching: .any)["provider-source"].firstMatch)
        XCTAssertFalse(button("mode-custom").exists)
        XCTAssertFalse(button("Add provider").exists)
        XCTAssertFalse(app.switches.firstMatch.exists)
    }
}
