import CoreGraphics
import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because only there a text field takes the keyboard.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PasswordSheetTests {
    /// An account that has got a password on another device.
    private struct Server: PersonService {
        func profile() async throws -> AccountProfile { AccountProfile(hasPassword: true) }
        func changePassword(from old: Secret?, to new: Secret) async throws { throw Failure.wrongPassword }
        func save(_ change: ProfileChange) async throws {}
        func photo() async throws -> CGImage { throw Failure.missing }
        func setPhoto(_ picture: URL) async throws -> CGImage { throw Failure.photoRefused }
        func removePhoto() async throws {}
        func deleteAccount(password: Secret?) async throws {}
    }

    /// Nothing else tells the person what is missing.
    @Test
    func aFieldThatIsAddedAfterARefusalGetsTheKeyboard() async throws {
        let window = try HostedWindow(PasswordSheet(Server(), profile: AccountProfile(hasPassword: false)) {})
        defer { window.close() }
        try await wait { window.focused?.textContentType == .newPassword }
        #expect(window.fields.count == 1)

        window.focused?.insertText("Quiet-River-77")
        window.focused?.insertText("\n")

        try await wait { window.focused?.textContentType == .password }
        #expect(window.fields.count == 2)
    }
}

extension AccountProfile {
    nonisolated fileprivate init(hasPassword: Bool) {
        let account = Account(id: "1", name: "Made-up Person", email: "person@example.org")
        self.init(account: account, hasPassword: hasPassword, hasPhoto: false, defaultInventory: nil)
    }
}
