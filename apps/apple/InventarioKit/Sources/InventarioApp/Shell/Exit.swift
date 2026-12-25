import InventarioCore
import SwiftUI

/// The way out of the account. Every button that signs out calls `ask`, and the question appears over the whole window.
@Observable
final class Exit {
    var isAsking = false
    var failure: Failure?
    private(set) var isLeaving = false
    @ObservationIgnored private let signOut: () async throws -> Void

    init(_ signOut: @escaping () async throws -> Void) {
        self.signOut = signOut
    }

    func ask() {
        isAsking = true
    }

    /// The server gets some seconds to end the session. When the device cannot forget the session, the person stays
    /// signed in and reads why.
    func leave() async {
        guard !isLeaving else { return }
        isLeaving = true
        defer { isLeaving = false }
        do {
            try await signOut()
        } catch {
            failure = error as? Failure
        }
    }
}

/// Asks before the sign-out, and says what it deletes.
struct ExitQuestion: ViewModifier {
    @Bindable var exit: Exit
    /// How many files are not on the server yet.
    let unsent: Int

    func body(content: Content) -> some View {
        content
            .disabled(exit.isLeaving)
            .overlay {
                if exit.isLeaving {
                    ProgressLine().background { Color.brandBackground.opacity(0.8).ignoresSafeArea() }
                }
            }
            .alert(Text(.Common.signOut), isPresented: $exit.isAsking) {
                Button(.Common.signOut, role: .destructive) { Task { await exit.leave() } }
                    .accessibilityIdentifier("confirm-sign-out")
                Button(.Common.cancel, role: .cancel) {}
            } message: {
                Text(question)
            }
            .alert(
                Text(exit.failure?.text ?? .Common.errorUnexpected),
                isPresented: Binding { exit.failure != nil } set: { _ in exit.failure = nil }
            ) {
                Button(.Common.close, role: .cancel) {}
            }
    }

    private var question: String {
        let question = String(localized: .Shell.signOutConfirmation)
        return unsent == 0 ? question : question + "\n\n" + String(localized: .Shell.unsentFilesDeleted(unsent))
    }
}

/// The row that signs out. A borrowed session has none: it ends where the operator has begun it.
struct SignOutButton: View {
    @Environment(Home.self) private var home
    @Environment(Exit.self) private var exit

    var body: some View {
        if !home.active.isBorrowed {
            Button(.Common.signOut, role: .destructive) { exit.ask() }
                .accessibilityIdentifier("sign-out")
        }
    }
}

/// The row that asks for another server.
struct ChangeServerButton: View {
    @Environment(Home.self) private var home
    @Environment(\.changeServer) private var changeServer

    var body: some View {
        if !home.active.isBorrowed {
            Button(.Start.changeServer) { changeServer() }
                .accessibilityIdentifier("change-server")
        }
    }
}
