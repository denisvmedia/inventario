import InventarioApp
import InventarioCore
import SwiftUI

/// The first view of the admin app.
public struct AdminRootView: View {
    private let connections: Connections

    /// `connections` is the only one of its plane in the process, also with several windows.
    public init(_ connections: Connections) {
        self.connections = connections
    }

    public var body: some View {
        ServerGate(connections, texts: .operator) { active in
            NotBuiltYet(active.connection.endpoint.label)
        } root: { _, account in
            NotBuiltYet(account.name)
        }
        .chosenTheme()
    }
}

extension ServerTexts {
    static let `operator` = ServerTexts(
        title: .Start.connectTitle, intro: .Start.connectIntro, warning: .Start.switchWarning
    )
}
