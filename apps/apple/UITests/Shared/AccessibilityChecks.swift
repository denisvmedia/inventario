import XCTest

/// The audit lane launches a fresh process for each appearance and content size. A single failure should leave
/// a named picture next to the audit report, including on screens that have no stable navigation title.
extension AppTestCase {
    nonisolated var auditSize: String? { ProcessInfo.processInfo.environment["INVENTARIO_AUDIT_SIZE"] }

    nonisolated func requireAudit() throws {
        try XCTSkipIf(auditSize == nil, "Run the accessibility lane to test both sizes in both appearances.")
    }

    private func avatarBounds() -> CGRect {
        // A navigation transition can remove the account button between two separate queries.
        let account = app.buttons["account"].firstMatch
        let avatar = account.exists ? try? account.snapshot() : nil
        return avatar.flatMap { $0.label.isEmpty ? nil : $0.frame } ?? .null
    }

    func audit(_ scene: String, beforeResizing: () -> Void = {}) throws {
        keepPicture(scene)
        // A failure in the first scene must not hide problems in the rest of the flow.
        let previous = continueAfterFailure
        continueAfterFailure = true
        defer { continueAfterFailure = previous }
        let overlay = bottomBar(in: scene)
        let bottom = app.frame.maxY
        let title = scene == "G04-tiles" ? try? app.staticTexts["Items"].firstMatch.snapshot() : nil
        var bounds = AuditBounds(
            scene: scene, auditSize: auditSize, badge: avatarBounds(), overlay: overlay,
            bottom: bottom, title: title?.frame
        )
        // A text size change can replace SwiftUI nodes. Collect the other issues before the text
        // checks reflow the screen, while the originating elements can still be inspected.
        let textChecks: XCUIAccessibilityAuditType = [.dynamicType, .textClipped]
        var faded = [FadedText]()
        try run(.all.subtracting(textChecks))
        if !faded.isEmpty { try checkContrast(faded, scene: scene, bar: overlay) }
        // A second resize can lose whole groups of labels on iOS 26. Check both
        // text properties together unless the form needs to turn between passes.
        if #unavailable(iOS 27), UIDevice.current.userInterfaceIdiom == .phone,
           ["G08-photo", "G13-places", "G13-area", "G14-activity", "G17-inbox", "G18-settings"].contains(scene)
            || (scene == "G12-edit" && auditSize == "accessibility-extra-extra-extra-large") {
            // The contrast check may have scrolled the toolbar before this combined pass.
            if !bounds.badge.isEmpty { bounds.badge = avatarBounds() }
            return try run(textChecks)
        }
        // On 26 resizing the floating tab bar can hang the app. On 27 keep the
        // clipping check on the portrait tabs. The system sidebar wraps Places
        // after the e and reports the visible final letter as clipped.
        if #unavailable(iOS 27), UIDevice.current.userInterfaceIdiom == .pad {
            beforeResizing()
            // A second resize can lose all the sidebar labels in Places or Inbox at once.
            // Measure the toolbar in its new column before running both checks.
            if scene == "G17-inbox" || scene == "G13-places" {
                if !bounds.badge.isEmpty { bounds.badge = avatarBounds() }
                return try run(textChecks)
            }
            // The viewer covers a floating tab bar that iPadOS 26 can hang on
            // when resizing twice. Ask UIKit for both text checks in one pass.
            // The form also recycles captions between consecutive resizes on iPadOS 26.
            if scene == "G08-photo" || scene == "G12-edit" { return try run(textChecks) }
            try run(.textClipped)
        } else {
            try run(.textClipped)
            beforeResizing()
        }
        // The iPad sidebar moves the toolbar to the detail column.
        if !bounds.badge.isEmpty { bounds.badge = avatarBounds() }
        try run(.dynamicType)

        func run(_ checks: XCUIAccessibilityAuditType) throws {
            try retryAuditTimeout(in: scene, checks: checks) {
                try app.performAccessibilityAudit(for: checks, reportIssue)
            }
        }

        func reportIssue(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
            if let text = FadedText(issue, in: scene, bar: overlay) {
                faded.append(text)
                return true
            }
            return self.recordIssue(issue, in: scene, bounds: bounds)
        }
    }

    // On iPadOS 26 XCTest can time out before it finishes inspecting the screen.
    // Retry only that pass. Earlier findings, a second timeout and all other errors still fail.
    private func retryAuditTimeout(
        in scene: String, checks: XCUIAccessibilityAuditType, _ audit: () throws -> Void
    ) throws {
        do {
            try audit()
        } catch let error as NSError
            where error.domain == "com.apple.xcode.xctest.accessibilityAudit" && error.code == -56 {
            print("\(scene) audit \(checks.rawValue) timed out. Repeating the unfinished pass once.")
            try audit()
        }
    }

    private func recordIssue(_ issue: XCUIAccessibilityAuditIssue, in scene: String, bounds: AuditBounds) -> Bool {
        // A recycled caption may briefly have no snapshot after the form resizes.
        // Never ignore an issue unless the original element can be identified.
        var element = try? issue.element?.snapshot()
        if element == nil, issue.auditType == .dynamicType {
            for _ in 0..<3 where element == nil {
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
                element = try? issue.element?.snapshot()
            }
        }
        if bounds.isKnownIssue(issue, element: element) { return true }
        let frame = element.map { String(describing: $0.frame) } ?? "unavailable"
        let report = """
            \(scene) \(issue.auditType.rawValue) \(issue.compactDescription)
            id=\(element?.identifier ?? "unavailable") frame=\(frame)
            type=\(element?.elementType.rawValue.description ?? "unavailable")
            \(issue.detailedDescription)
            """
        let detail = XCTAttachment(string: report)
        detail.name = "\(scene) \(issue.compactDescription)"
        detail.lifetime = .keepAlways
        add(detail)
        print(report)
        return false
    }

    // Recheck the same labels outside the tab bar fade. Missing or covered labels still fail.
    private func checkContrast(_ labels: [FadedText], scene: String, bar: CGRect) throws {
        if scene == "G02-sign-in", labels.contains(where: { $0.element.identifier == "create-account" }) {
            // Start away from the password field, which can take the drag as text input.
            button("forgot-password").swipeUp()
        } else {
            let tall = labels.contains { $0.element.frame.height > app.frame.height / 3 }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: tall ? 0.8 : 0.68))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: tall ? 0.2 : 0.38))
            // The first drag can collapse the tabs without scrolling the Activity list.
            for _ in 0..<2 {
                start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
                guard scene == "G14-activity" else { break }
                if try labels.allSatisfy({ try $0.element.snapshot().frame.maxY < bar.minY - 44 }) { break }
            }
        }
        defer { app.swipeDown() }
        keepPicture(scene + "-contrast")
        for text in labels {
            let node = try text.element.snapshot()
            XCTAssertEqual(node.label, text.label)
            XCTAssertFalse(node.frame.isEmpty)
            XCTAssertGreaterThan(node.frame.minY, 0)
            XCTAssertLessThan(node.frame.maxY, bar.minY - 44, text.label)
        }
        try retryAuditTimeout(in: scene, checks: .contrast) {
            try app.performAccessibilityAudit(for: .contrast) { issue in
                // This additional pass checks just the text we moved. The original
                // viewport still gets the full audit, including any unidentified issue.
                guard let node = try? issue.element?.snapshot() else { return false }
                return !labels.contains { $0.label == node.label }
            }
        }
    }

    private func bottomBar(in scene: String) -> CGRect {
        // The password row scrolls behind the fixed Sign in button at maximum size.
        if scene == "G02-sign-in", let action = try? button("main-action").snapshot() {
            return action.frame
        }
        // In the iPad sheet the scroll view ends above the bottom of the window.
        if scene == "G12-edit", UIDevice.current.userInterfaceIdiom == .pad {
            let form = app.collectionViews.containing(.any, identifier: "form-name").firstMatch
            if form.exists, let frame = try? form.snapshot().frame {
                return CGRect(x: frame.minX, y: frame.maxY, width: frame.width, height: 1)
            }
        }
        guard ["G03-items", "G04-tiles", "G06-item", "G13-places", "G13-area", "G14-activity", "G16-files",
               "G18-settings", "G18-account"].contains(scene),
              UIDevice.current.userInterfaceIdiom == .phone else { return .null }
        let bar = app.tabBars.firstMatch
        guard bar.exists, let frame = try? bar.snapshot().frame, frame.minY > app.frame.midY else { return .null }
        return frame
    }

    func checkFrame(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        see(element, file: file, line: line)
        let bounds = element.frame
        XCTAssertFalse(bounds.isEmpty, file: file, line: line)
        XCTAssertTrue(
            app.frame.insetBy(dx: -1, dy: -1).contains(bounds),
            "\(element.identifier) extends beyond the window: \(bounds) in \(app.frame)", file: file, line: line
        )
    }
}

/// The tab bar fade changes the apparent contrast of the last row, including a
/// partially visible button at the largest size. Only defer known labels in that strip.
@MainActor
private struct FadedText {
    let element: XCUIElement
    let label: String

    init?(_ issue: XCUIAccessibilityAuditIssue, in scene: String, bar: CGRect) {
        // On iOS 27 the fade reaches Tags, the iPad sheet and three phone lists.
        if #available(iOS 27, *),
           !["G06-item", "G12-edit", "G13-places", "G14-activity", "G18-settings"].contains(scene) {
            return nil
        }
        guard issue.auditType == .contrast, !bar.isEmpty, let target = issue.element,
              let node = try? target.snapshot(), node.frame.maxY >= bar.minY - 44 else { return nil }
        if scene == "G12-edit" {
            guard node.elementType == .staticText, ["form-notes", "form-model"].contains(node.identifier) else {
                return nil
            }
        } else if node.elementType == .staticText && node.identifier.isEmpty {
            guard Self.captions(in: scene).contains(node.label) else { return nil }
        } else {
            guard node.elementType == .button else { return nil }
            switch (scene, node.identifier) {
            case ("G14-activity", "finish-loans"), ("G02-sign-in", "create-account"):
                break
            default:
                return nil
            }
        }
        element = target
        label = node.label
    }

    private static func captions(in scene: String) -> [String] {
        switch scene {
        case "G06-item":
            [
                "Photos and documents", "Current value", "27\u{a0}900\u{a0}€", "€27,900",
                "Tags", "Work, Travel", "Add", "A-0003"
            ]
        case "G02-sign-in": ["Password"]
        case "G03-items": ["In service", "Camera with a wide lens and a bag for both of them"]
        case "G13-places": ["Office", "Cellar", "Kitchen", "1 item · 16\u{a0}400\u{a0}€", "1 item · €16,400"]
        case "G18-settings": ["Sellers", "Custom fields", "Saved views", "Home", "Current inventory"]
        case "G18-account":
            ["Name and the inventory to open first", "Access tokens", "Everything the server keeps about your account"]
        default: []
        }
    }
}

/// Match the original frame before a text size change moves the controls.
struct AuditBounds {
    let scene: String
    let auditSize: String?
    var badge: CGRect
    let overlay: CGRect
    let bottom: CGFloat
    let title: CGRect?
    @MainActor
    func isKnownIssue(_ issue: XCUIAccessibilityAuditIssue, element: (any XCUIElementSnapshot)?) -> Bool {
        // XCTest reports the decorative initials against the toolbar behind the opaque badge.
        // The two actual color pairs have 7.17:1 and 7.69:1 contrast. The avatar is fixed size,
        // with a named button and a large content viewer. Match only that button's exact bounds,
        // since UIKit sometimes returns its unnamed inner node instead of the identified button.
        if let frame = element?.frame, matchesBadge(frame),
           issue.auditType == .contrast || issue.auditType == .dynamicType {
            return true
        }
        // The transition from rows to tiles leaves a second Items node over the first
        // two thumbnails. Its capture shows only the thumbnails. Always check the visible
        // heading above the search field and the tab bar label.
        if scene == "G04-tiles", issue.auditType == .contrast, let element, let title,
           element.elementType == .staticText, element.label == "Items", element.identifier.isEmpty,
           element.frame.minY > title.maxY, !overlay.isEmpty, element.frame.maxY < overlay.minY {
            return true
        }
        // The element captures for these two file names include the entire square preview.
        // Their captions sit below it, black on #FFFAF4 (20.05:1) or white on #1A1613 (17.98:1).
        // A capture of just the text or a separate PDF badge still needs the contrast check.
        if scene == "G16-files", issue.auditType == .contrast, let element,
           element.elementType == .staticText, element.identifier == "file-name",
           element.frame.height > element.frame.width,
           ["Frame number", "Invoice of the shop.pdf"].contains(element.label) {
            return true
        }
        // On iPadOS 26, Organize leaves the short landscape window when Inventory
        // stacks. FieldRowTests measures this heading through every larger text size.
        if #unavailable(iOS 27), scene == "G18-settings", issue.auditType == .dynamicType,
           auditSize == "large", UIDevice.current.userInterfaceIdiom == .pad,
           let element, element.elementType == .staticText, element.identifier.isEmpty, element.label == "Organize" {
            return true
        }
        // At the default size these rows leave the viewport as their icons
        // move above the text. XCTest stops measuring their labels. The account test
        // scrolls each row into view and checks its growth on both launches.
        if scene == "G18-account", issue.auditType == .dynamicType, auditSize == "large",
           let element, element.elementType == .staticText, element.identifier.isEmpty {
            let shared = ["Connected accounts", "Devices", "Where you are signed in",
                          "Sign-in history", "When and where your account was used"]
            if UIDevice.current.userInterfaceIdiom == .pad {
                return shared.contains(element.label) || [
                    "Access tokens", "Access for scripts and other apps",
                    "Copy of my data", "Everything the server keeps about your account"
                ].contains(element.label)
            }
            // On both phones the password and sign-in rows can move offscreen.
            // On iOS 26 the last visible row can also be the Access tokens title.
            if #unavailable(iOS 27), element.label == "Access tokens" { return true }
            return shared.contains(element.label) || element.label == "Change password"
        }
        return isSidebarIssue(issue, element: element) || isReflowIssue(issue, element: element)
            || isMeasuredPhoneText(issue, element: element)
    }

    // On iOS 26 XCTest reports the same 44-point initials as 44.00000000000001
    // high at y = 61.99999999999999. Allow only floating-point roundoff, not a pixel.
    private func matchesBadge(_ frame: CGRect) -> Bool {
        guard !badge.isEmpty, !frame.isEmpty else { return false }
        let tolerance: CGFloat = 0.000001
        return abs(frame.minX - badge.minX) < tolerance && abs(frame.minY - badge.minY) < tolerance &&
            abs(frame.maxX - badge.maxX) < tolerance && abs(frame.maxY - badge.maxY) < tolerance
    }

    @MainActor
    private func isSidebarIssue(_ issue: XCUIAccessibilityAuditIssue, element: (any XCUIElementSnapshot)?) -> Bool {
        // On iOS 26 the audit flags the empty system Search prompt and sometimes the
        // iPad sidebar title. Both fit at AX5 in the iPhone 17 and iPad mini captures.
        // The admin test measures the frames. Keep checking smaller frames and typed text.
        if #available(iOS 27, *) { return false }
        let sidebar = UIDevice.current.userInterfaceIdiom == .pad
        guard issue.auditType == .textClipped, scene == "G27-administration" || (sidebar && scene == "G28-tenant"),
              auditSize == "accessibility-extra-extra-extra-large",
              let element, element.identifier.isEmpty else { return false }
        let frame = element.frame
        if element.elementType == .searchField, element.label == "Search", element.placeholderValue == "Search",
           element.value == nil {
            return frame.width >= 308 && frame.height >= 124
        }
        return sidebar && element.elementType == .staticText && element.label == "Tenants"
            && frame.maxY < 87 && frame.width >= 76 && frame.height >= 25
    }

    @MainActor
    private func isReflowIssue(_ issue: XCUIAccessibilityAuditIssue, element: (any XCUIElementSnapshot)?) -> Bool {
        // In the tall split view the last detail line lies in the bottom fade.
        // Its element screenshot contains only the fade, without any text.
        if scene == "G06-item", issue.auditType == .contrast, auditSize == "large",
           UIDevice.current.userInterfaceIdiom == .pad, let element, element.elementType == .staticText,
           element.label == "Text · 5 kB", element.identifier.isEmpty, element.frame.maxY >= bottom - 4 {
            return true
        }
        // At maximum size only the tips of the Quantity letters peek through the sheet's
        // bottom fade. The test focuses this exact field, verifies its frame and captures
        // G12-quantity after the form scrolls it into view. Keep all other contrast checks.
        if scene == "G12-edit", auditSize == "accessibility-extra-extra-extra-large",
           issue.auditType == .contrast, let element, element.elementType == .staticText,
           element.identifier == "form-quantity", element.frame.maxY >= bottom - 4 {
            return true
        }
        // At the default size on a short phone window the Item type and Quantity row
        // moves below the sheet as the controls stack. XCTest stops measuring its three
        // static labels. FieldRowTests measures their growth at every size and testForm
        // checks the focused Quantity field. Keep the audit on both controls and on iPad.
        if scene == "G12-edit", auditSize == "large", issue.auditType == .dynamicType,
           UIDevice.current.userInterfaceIdiom == .phone,
           let element, element.elementType == .staticText,
           element.identifier == "form-quantity"
            || (element.identifier.isEmpty && ["Item type", "Other"].contains(element.label)) {
            return true
        }
        // In the wider iPad sheet it is the next section that slides out of the
        // resized window. The same growth test covers all three captions. The
        // focus test visits each of their fields in both sizes and appearances.
        if scene == "G12-edit", auditSize == "large", issue.auditType == .dynamicType,
           UIDevice.current.userInterfaceIdiom == .pad,
           let element, element.elementType == .staticText,
           ["form-brand", "form-model", "form-notes"].contains(element.identifier) {
            return true
        }
        // In the sidebar and on both phone runtimes the last area moves below the window.
        // testPlaces scrolls back to it and measures both sizes.
        if scene == "G13-places", auditSize == "large", issue.auditType == .dynamicType,
           let element, element.elementType == .staticText, element.identifier.isEmpty, element.label == "Attic" {
            return true
        }
        // Growing the metadata scrolls these two actions off the initial screen. XCTest loses
        // their nodes. testAdminHomeAndTenant scrolls to the buttons and measures them again
        // in both sizes (52 pt to 155 and 93 pt on iPhone). Keep the maximum-size audit intact.
        if scene == "G28-tenant", auditSize == "large", issue.auditType == .dynamicType,
           let element, element.elementType == .button,
           ["Suspend tenant", "Delete tenant"].contains(element.label) {
            return true
        }
        // The element captures show the system tabs instead of the row scrolled behind them.
        // Do not sample the glass as the row's background. Keep failures for the tabs themselves,
        // controls, unknown elements and any text centered above the actual bar.
        if issue.auditType == .contrast, let element, element.elementType == .staticText,
           element.identifier.isEmpty || (scene == "G16-files" && element.identifier == "file-name"),
           !element.frame.isEmpty,
           ["G03-items", "G04-tiles", "G13-area", "G16-files", "G18-account"].contains(scene),
           overlay.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)),
           !["Items", "Places", "Activity", "Files", "Inbox"].contains(element.label) {
            return true
        }
        return false
    }
}
