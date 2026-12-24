import InventarioCore
import SwiftUI

/// The first view of the inventory app.
public struct RootView: View {
    private let connections: Connections

    /// `connections` is the only one of its plane in the process, also with several windows.
    public init(_ connections: Connections) {
        self.connections = connections
    }

    public var body: some View {
        ServerGate(connections, texts: .inventory, hasArtwork: true) { active in
            SignInScreen(active.connection, offersAccounts: true)
        } root: { _, account in
            NotBuiltYet(account.name)
        }
    }
}
