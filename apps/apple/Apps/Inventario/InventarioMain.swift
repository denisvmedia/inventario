import InventarioApp
import InventarioCore
import SwiftUI

@main
struct InventarioMain: App {
    private let connections = Connections.ofThisApp(plane: .inventory)

    init() { ContinuedUploads.register() }

    var body: some Scene {
        WindowGroup {
            RootView(connections)
        }
        .commands { InventoryCommands() }
    }
}
