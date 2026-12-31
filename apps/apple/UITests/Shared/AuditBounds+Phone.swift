import XCTest

extension AuditBounds {
    // The iOS 26 phone audit sometimes loses a group of labels during a resize.
    // Match only the affected elements at the observed size. AccessibilityTests
    // also measures their controls on separate launches in both appearances.
    @MainActor
    func isMeasuredPhoneText(
        _ issue: XCUIAccessibilityAuditIssue, element: (any XCUIElementSnapshot)?
    ) -> Bool {
        guard #unavailable(iOS 27), UIDevice.current.userInterfaceIdiom == .phone,
              issue.auditType == .dynamicType, let element else { return false }
        let maximum = auditSize == "accessibility-extra-extra-extra-large"
        guard maximum || auditSize == "large" else { return false }
        let height = element.frame.height
        switch scene {
        case "G14-activity":
            // Three chips scroll out of sight. Only Upcoming and the filter remain
            // visible at maximum size. checkActivityGrowth measures all five controls.
            if element.elementType == .button {
                let chips = maximum ? ["part-upcoming"] : ["part-upcoming", "part-loans", "part-services",
                                                           "part-maintenance"]
                return chips.contains(element.identifier) && abs(height - (maximum ? 67 : 44)) < 1
            }
            return element.elementType == .staticText && element.identifier.isEmpty
                && element.label == "Next 30 days" && abs(height - (maximum ? 59 : 44)) < 1
        case "G08-photo":
            // XCTest separates the two lines of the combined viewer title during
            // the audit. testPhoto measures the header growing from 35 to 90 pt.
            guard element.elementType == .staticText, element.identifier.isEmpty else { return false }
            return (element.label == "Wide" && abs(height - (maximum ? 47 : 18)) < 1)
                || (element.label == "2 of 9" && abs(height - (maximum ? 42 : 16)) < 1)
        case "G13-places", "G17-inbox":
            return maximum && matchesExpandedRow(element)
        case "G13-area":
            // Growing the chips moves the first item down. XCTest can lose its name
            // in either direction. testPlaces measures the name itself (20 to 63 pt),
            // its row and the subtitle on separate launches.
            guard element.elementType == .staticText else { return false }
            return (maximum && element.identifier == "place-about" && abs(height - 59) < 1)
                || (element.identifier.isEmpty && element.label == "Fridge"
                    && abs(height - (maximum ? 63 : 20)) < 1)
        default:
            return false
        }
    }

    private func matchesExpandedRow(_ element: any XCUIElementSnapshot) -> Bool {
        let height = element.frame.height
        // At the largest size the Inbox filters scroll horizontally and the
        // entry stacks. checkInboxGrowth measures the two buttons and the entry.
        if scene == "G17-inbox", element.elementType == .button {
            return ["reason-", "reason-draft"].contains(element.identifier) && abs(height - 67) < 1
        }
        guard element.elementType == .staticText, element.identifier.isEmpty else { return false }
        if scene == "G17-inbox" {
            return (element.label == "Fridge" && abs(height - 63) < 1)
                || (element.label == "Needs review" && abs(height - 59) < 1)
        }
        // The large location and both area rows reflow at once. XCTest can
        // lose their inner labels together. checkPlaceGrowth measures all three.
        switch element.label {
        case "Flat": return abs(height - 67) < 1
        case "Living room": return abs(height - 145) < 1
        case "Kitchen": return abs(height - 63) < 1
        case "9 items · €125,500", "1 item · €16,400": return abs(height - 117) < 1
        default: return false
        }
    }
}
