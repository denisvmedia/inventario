import InventarioApp
import InventarioCore
import SwiftUI

/// The first view of the admin app.
public struct AdminRootView: View {
    private let connections: Connections
    @State private var storageFailure = false
    private let lock: LockKeeper

    /// `connections` is the only one of its plane in the process, also with several windows.
    public init(_ connections: Connections) {
        self.connections = connections
        lock = .ofThisApp(.operator)
    }

    public var body: some View {
        LockGate(lock, connections: connections) {
            await connections.unsentWhileActing()
        } content: {
            ServerGate(connections, texts: .operator) { active in
                OperatorSignIn(active)
            } root: { active, account in
                OfficeView(active, account, connections: connections) { try await connections.signOut(of: active) }
            }
        }
        .onChange(of: lock.isOn) { updateSession() }
        .alert(Text(Failure.storage.text), isPresented: $storageFailure) {
            Button(.Office.retry) { updateSession() }
            Button(.Shared.cancel, role: .cancel) {}
        }
        .chosenTheme()
    }

    private func updateSession() {
        Task {
            do {
                try await connections.lockChanged()
            } catch {
                storageFailure = true
            }
        }
    }
}

extension LockTexts {
    static let `operator` = LockTexts(
        title: .Office.lockTitle, about: .Office.lockAbout, whenOff: .Office.lockSummaryOff
    )
}

extension ServerTexts {
    static let `operator` = ServerTexts(
        title: .Start.connectTitle, intro: .Start.connectIntro, warning: .Start.switchWarning
    )
}
