import CoreGraphics
import SwiftUI
import Synchronization
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because the position of a switch and the text of a field are those of the system there.
@MainActor
@Suite(.timeLimit(.minutes(5)))
struct InventoryFormTests {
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

    // MARK: - Deletion

    /// The server never deletes an inventory for an account without a password, so there is nothing to fill in. The
    /// keyboard would cover what the deletion does.
    @Test(arguments: [(true, 2), (false, 0)])
    func theFormForADeletionNeedsAPassword(hasPassword: Bool, fields: Int) async throws {
        let server = Server(hasPassword: hasPassword)
        let inventory = Inventory(
            id: "home", slug: "home", name: "Home", icon: "", description: "", currency: "EUR", role: .owner,
            hiddenSections: [], isMigrating: false
        )
        let sheet = DeleteInventorySheet(
            server, person: server, inventory: inventory, unsent: 0, reload: {}, onDeleted: {}
        )
        let window = try HostedWindow(sheet.environment(Uploads()))
        defer { window.close() }

        try await wait { server.isAsked }
        try await Task.sleep(for: .milliseconds(500))

        #expect(window.fields.count == fields)
        #expect(window.focused == nil)
    }
}

/// An account with or without a password.
private final class Server: InventorySettingsService, PersonService {
    private let hasPassword: Bool
    private let wasAsked = Mutex(false)
    var isAsked: Bool { wasAsked.withLock { $0 } }

    nonisolated init(hasPassword: Bool) {
        self.hasPassword = hasPassword
    }

    func profile() async throws -> AccountProfile {
        wasAsked.withLock { $0 = true }
        let account = Account(id: "1", name: "Made-up Person", email: "person@example.org")
        return AccountProfile(account: account, hasPassword: hasPassword, hasPhoto: false, defaultInventory: nil)
    }

    func save(_ details: InventoryDetails, of inventory: Inventory) async throws -> Inventory { inventory }
    func hide(_ sections: Set<InventorySection>, of inventory: Inventory) async throws -> Inventory { inventory }
    func leave(_ inventory: Inventory) async throws {}
    func delete(_ inventory: Inventory, password: Secret) async throws {}
    func save(_ change: ProfileChange) async throws {}
    func photo() async throws -> CGImage { throw Failure.missing }
    func setPhoto(_ picture: URL) async throws -> CGImage { throw Failure.photoRefused }
    func removePhoto() async throws {}
    func changePassword(from old: Secret?, to new: Secret) async throws {}
    func deleteAccount(password: Secret?) async throws {}
}

extension UIView {
    fileprivate var switches: [UISwitch] {
        (self as? UISwitch).map { [$0] } ?? subviews.flatMap(\.switches)
    }
}
