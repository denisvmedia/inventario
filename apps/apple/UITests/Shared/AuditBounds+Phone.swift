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
            guard maximum, element.elementType == .staticText, element.identifier.isEmpty else { return false }
            return (element.label == "Wide" && abs(height - 47) < 1)
                || (element.label == "2 of 9" && abs(height - 42) < 1)
        case "G13-area":
            // Both the subtitle and the first item move down as the chips grow.
            // testPlaces measures the subtitle and the Fridge row across launches.
            guard maximum, element.elementType == .staticText else { return false }
            return (element.identifier == "place-about" && abs(height - 59) < 1)
                || (element.identifier.isEmpty && element.label == "Fridge" && abs(height - 63) < 1)
        default:
            return false
        }
    }
}
