import InventarioCore
import SwiftUI
import Testing
import UIKit

@testable import InventarioApp

/// Runs inside the app, because the position of a switch and the text of a field are those of the system there.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct InventorySettingsTests {
    /// A switch whose change the server refuses at once.
    private struct Page: View {
        let switches: InstantSwitches<Int>
        let failure: Failure?

        var body: some View {
            List {
                InstantSwitch(
                    title: .Inventory.webMaintenance, id: 1, isOn: true, switches: switches, identifier: "switch"
                ) { _ in
                    if let failure { throw failure }
                }
            }
        }
    }

    /// iOS 26 misses a value that changes and goes back in one update.
    @Test
    func aRefusedSwitchIsBackOnTheScreen() async throws {
        let switches = InstantSwitches<Int>()
        let window = try HostedWindow(Page(switches: switches, failure: .expired))
        defer { window.close() }
        try await wait { window.window.switches.count == 1 }
        let toggle = try #require(window.window.switches.first)
        #expect(toggle.isOn)

        toggle.setOn(false, animated: false)
        toggle.sendActions(for: .valueChanged)
        try await wait { switches.refusal != nil }

        try await wait { toggle.isOn }
        #expect(switches.refusal?.failure == .expired)
    }

    /// The person reads the rule at the field, and the server is not asked.
    @Test
    func daysThatTheServerRefusesStayInTheForm() async throws {
        var asked: [[Int]] = []
        let window = try HostedWindow(LeadTimeSheet(time: .warranties, days: [30]) {
            asked.append($0)
            return EmailSettings()
        } onSaved: { _ in })
        defer { window.close() }
        try await wait { window.focused?.text == "30" }

        window.focused?.insertText(", 400")
        try await wait { window.focused?.text == "30, 400" }
        window.focused?.insertText("\n")
        try await Task.sleep(for: .milliseconds(300))
        #expect(asked.isEmpty)
        // Return takes the keyboard away, and the refusal brings it back.
        try await wait { window.focused != nil }

        for _ in 0..<5 { window.focused?.deleteBackward() }
        window.focused?.insertText(", 7 7")
        try await wait { window.focused?.text == "30, 7 7" }
        window.focused?.insertText("\n")
        try await wait { !asked.isEmpty }
        #expect(asked == [[30, 7]])
    }
}

extension UIView {
    fileprivate var switches: [UISwitch] {
        (self as? UISwitch).map { [$0] } ?? subviews.flatMap(\.switches)
    }
}
