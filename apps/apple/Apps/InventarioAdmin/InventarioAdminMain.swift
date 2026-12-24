import InventarioAdminApp
import InventarioCore
import SwiftUI

@main
struct InventarioAdminMain: App {
    private let connections = Connections.ofThisApp(plane: .operator)

    var body: some Scene {
        WindowGroup {
            AdminRootView(connections)
        }
    }
}
