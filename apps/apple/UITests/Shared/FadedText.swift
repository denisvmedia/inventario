import XCTest

/// A fade at the bottom of a list or sheet changes the apparent contrast of the last row, including a
/// partially visible button at the largest size. Only defer known labels in that strip.
@MainActor
struct FadedText {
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
            guard Self.isFormCaption(node, bottom: bar.minY) else { return nil }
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

    private static func isFormCaption(_ node: any XCUIElementSnapshot, bottom: CGFloat) -> Bool {
        guard node.elementType == .staticText else { return false }
        if UIDevice.current.userInterfaceIdiom == .phone {
            // Recheck only the exact caption crossing the lower edge. A fully visible failure stands.
            return node.identifier.isEmpty && node.label == "Item type"
                && node.frame.minY < bottom && node.frame.maxY >= bottom
        }
        return ["form-notes", "form-model"].contains(node.identifier)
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
