import XCTest

final class AccessibilityTests: ScenarioTestCase {
    func testAdminHomeAndTenant() throws {
        try requireAudit()
        launch()
        connect(to: server)
        signIn(as: "operator@backoffice.test", with: Seed.password)
        let tenant = app.buttons.matching(identifier: "tenant")
            .matching(NSPredicate(format: "label CONTAINS 'Default Tenant'")).firstMatch
        reach(tenant)
        if #unavailable(iOS 27), auditSize == "accessibility-extra-extra-extra-large" {
            let title = app.navigationBars.staticTexts["Tenants"].firstMatch
            let search = app.searchFields["Search"].firstMatch
            checkFrame(title)
            checkFrame(search)
            XCTAssertGreaterThanOrEqual(search.frame.width, 308)
            XCTAssertGreaterThanOrEqual(search.frame.height, 124)
            if UIDevice.current.userInterfaceIdiom == .pad {
                XCTAssertGreaterThanOrEqual(title.frame.width, 76)
                XCTAssertGreaterThanOrEqual(title.frame.height, 25)
            }
            XCTAssertLessThan(title.frame.maxY, search.frame.minY)
        }
        try audit("G27-administration")
        press(tenant)
        reach(button("tenant-users"))
        try audit("G28-tenant")
        let edit = button("edit-tenant")
        if !edit.exists || !edit.isHittable { scroll(to: edit) }
        reach(edit)
        XCTAssertEqual(edit.label, "Edit")
        XCTAssertGreaterThanOrEqual(edit.frame.width, 44)
        XCTAssertGreaterThanOrEqual(edit.frame.height, 44)
        // The last two actions move below the first screen as the tenant metadata grows.
        // Measure the actual buttons after scrolling the list, without activating either one.
        let delete = button("Delete tenant")
        if !delete.exists || !delete.isHittable { scroll(to: delete) }
        for action in [button("Suspend tenant"), delete] {
            reach(action)
            checkFrame(action)
            print("G28 action \(action.label) at \(auditSize ?? ""): \(action.frame.height) pt")
            XCTAssertGreaterThanOrEqual(action.frame.height, auditSize == "large" ? 44 : 64)
        }
        keepPicture("G28-tenant-actions")
    }
}
