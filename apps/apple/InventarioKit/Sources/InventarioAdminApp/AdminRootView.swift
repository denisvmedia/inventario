import InventarioApp
import InventarioCore
import SwiftUI

/// The first view of the admin app.
public struct AdminRootView: View {
    private let connections: Connections
    private let lock: LockKeeper

    /// `connections` is the only one of its plane in the process, also with several windows.
    public init(_ connections: Connections) {
        self.connections = connections
        lock = .ofThisApp(.operator)
    }

    public var body: some View {
        LockGate(lock, connections: connections) {
            ServerGate(connections, texts: .operator) { active in
                OperatorSignIn(active)
            } root: { active, account in
                OfficeView(active, account) { try await connections.signOut(of: active) }
            }
        }
        .chosenTheme()
    }
}

extension LockTexts {
    static let `operator` = LockTexts(title: .Office.lockTitle, about: .Office.lockAbout)
}

extension ServerTexts {
    static let `operator` = ServerTexts(
        title: .Start.connectTitle, intro: .Start.connectIntro, warning: .Start.switchWarning
    )
}
