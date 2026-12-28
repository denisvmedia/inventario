import XCTest

final class GalleryTests: GalleryCase {
    func testAdmin() {
        orientForGallery()
        launch()
        connect(to: server)
        signIn(as: "operator@backoffice.test", with: Seed.password)

        let tenant = app.buttons.matching(identifier: "tenant")
            .matching(NSPredicate(format: "label CONTAINS 'Default Tenant'")).firstMatch
        scene("27-administration", showing: tenant)
        press(tenant)
        press(button("tenant-users"))
        scene("28-tenant", showing: button("tenant-user"))
        type("teammate\n", into: app.searchFields["Search by name or email"].firstMatch)
        let teammate = app.buttons.matching(identifier: "tenant-user")
            .matching(NSPredicate(format: "label CONTAINS %@", Seed.teammate)).firstMatch
        press(teammate)
        press(button("act-as"))
        press(app.alerts.buttons["Sign in as the user"])
        see(app.staticTexts["acting-as"].firstMatch)
        scene("29-acting", showing: item("Bicycle"))
        press(button("end-acting"))
        see(button("act-as"))
    }
}
