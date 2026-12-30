import XCTest

/// The back office and the inventory the operator opens for support.
final class OfficeScenarioTests: ScenarioTestCase {
    private func visitTeammate() {
        let start = button("act-as")
        reach(start)
        XCTAssertEqual(start.label, "Sign in as the user")
        start.tap()
        press(app.alerts.buttons["Sign in as the user"])
        see(item("Bicycle"))
        let banner = app.staticTexts["acting-as"].firstMatch
        see(banner)
        XCTAssertEqual(banner.label, "You are signed in as Test Teammate")
        let remaining = app.staticTexts["acting-left"].firstMatch
        see(remaining)
        let initial = remaining.label
        XCTAssertNotNil(initial.range(of: #"^Time left: [0-9]+:[0-5][0-9]$"#, options: .regularExpression), initial)
        XCTAssertEqual(button("end-acting").label, "End")
        keepPicture("A01-acting")
        let account = button("account")
        see(account)
        XCTAssertLessThanOrEqual(button("end-acting").frame.maxY, account.frame.minY)
        openSettings()
        press(button("open-account"))
        scroll(to: button("edit-profile"))
        see(button("edit-profile"))
        XCTAssertFalse(button("change-password").exists)
        scroll(to: button("two-step"))
        see(button("two-step"))
        XCTAssertFalse(button("two-step").isEnabled)
        scroll(to: button("sign-in-history"))
        see(button("sign-in-history"))
        XCTAssertFalse(button("access-tokens").exists)
        XCTAssertFalse(button("personal-export").exists)
        // The banner should stay accessible and keep counting down while navigating.
        see(remaining)
        XCTAssertNotEqual(remaining.label, initial)
        keepPicture("A01-account")
        // The operator's own navigation stack remains mounted behind this inventory.
        let accountBar = app.navigationBars["Account"]
        press(accountBar.buttons["BackButton"].firstMatch)
        wait("The account stays open") { !accountBar.exists }
        scroll(to: button("about"))
        see(button("about"))
        XCTAssertFalse(button("change-server").exists)
        XCTAssertFalse(button("sign-out").exists)
        XCTAssertFalse(button("delete-account").exists)
        keepPicture("A01-settings")
        press(button("end-acting"))
        wait("The borrowed session banner stays after End") { !banner.exists && !remaining.exists }
    }

    private func openTenant(as email: String) {
        launch()
        connect(to: server)
        signIn(as: email, with: Seed.password)
        let tenant = app.buttons.matching(identifier: "tenant")
            .matching(NSPredicate(format: "label CONTAINS 'Default Tenant'")).firstMatch
        press(tenant)
        see(button("tenant-users"))
    }

    // parity:A01
    func testA01AnOperatorOpensTheTeammateInventoryAndSignsOut() {
        openTenant(as: "operator@backoffice.test")
        scroll(to: button("edit-tenant"))
        see(button("edit-tenant"))
        keepPicture("admin-tenant")
        scroll(to: button("tenant-users"), towardTop: true)
        press(button("tenant-users"))
        let field = app.searchFields["Search by name or email"].firstMatch
        type("teammate\n", into: field)
        let teammate = app.buttons.matching(identifier: "tenant-user")
            .matching(NSPredicate(format: "label CONTAINS %@", Seed.teammate)).firstMatch
        press(teammate)
        see(app.descendants(matching: .any)["user-details"].firstMatch)
        let email = app.staticTexts["Email"].firstMatch
        see(email)
        XCTAssertEqual(email.value as? String, Seed.teammate)
        scroll(to: button("block-user"))
        see(button("block-user"))
        keepPicture("admin-user")
        visitTeammate()
        see(button("block-user"))
        see(button("act-as"))

        let back = app.navigationBars.buttons["BackButton"].firstMatch
        press(back)
        see(teammate)
        let failures = app.segmentedControls.buttons["Failures"].firstMatch
        let menu = button("office-tabs")
        // In a split view the sidebar stays visible while search fills the detail toolbar.
        let sidebarVisible = (failures.exists && failures.isHittable) || (menu.exists && menu.isHittable)
        if !sidebarVisible {
            let close = app.navigationBars.buttons["Close"].firstMatch
            wait("The Users toolbar did not return") { back.exists || close.exists }
            if close.exists { press(close) }
            press(back)
            see(button("tenant-users"))
            press(back)
        }
        // OfficeView switches to a menu at accessibility text sizes.
        wait("The office picker did not return") { failures.exists || menu.exists }
        if failures.exists {
            press(failures)
        } else {
            press(menu)
            press(app.buttons["Failures"].firstMatch)
        }
        see(button("discard-older"))
        keepPicture("admin-failures")
        press(button("account"))
        let role = app.descendants(matching: .any)["role"].firstMatch
        see(role)
        XCTAssertTrue(role.label.contains("Platform administrator"))
        keepPicture("admin-settings")
        signOut(below: role)
    }

    private func signOut(below role: XCUIElement) {
        let tablet = UIDevice.current.userInterfaceIdiom == .pad
        if tablet {
            XCUIDevice.shared.orientation = .landscapeLeft
            wait("Settings did not rotate") { self.app.frame.width > self.app.frame.height && role.isHittable }
        }
        scroll(to: button("sign-out"))
        press(button("sign-out"))
        press(app.alerts.buttons["Sign out"])
        see(self.field("email"))
        if tablet {
            XCUIDevice.shared.orientation = .portrait
            wait("Sign-in did not rotate back") { self.app.frame.height > self.app.frame.width }
        }
    }

    func testSupportSeesTheTenantWithoutControlsForChangingIt() {
        openTenant(as: "support@backoffice.test")
        XCTAssertFalse(button("new-tenant").exists)
        XCTAssertFalse(button("edit-tenant").exists)
        XCTAssertFalse(button("Delete tenant").exists)
        XCTAssertFalse(button("Suspend tenant").exists)
        scroll(to: button("tenant-recognition"))
        press(button("tenant-recognition"))
        see(app.descendants(matching: .any)["provider-source"].firstMatch)
        XCTAssertFalse(button("mode-custom").exists)
        XCTAssertFalse(button("Add provider").exists)
        XCTAssertFalse(app.switches.firstMatch.exists)
    }
}
