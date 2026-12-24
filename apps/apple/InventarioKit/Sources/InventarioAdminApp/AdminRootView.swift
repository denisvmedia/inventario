import InventarioApp
import InventarioCore
import SwiftUI

/// The first view of the admin app.
public struct AdminRootView: View {
    private let app: AppInfo

    public init(app: AppInfo = .current) {
        self.app = app
    }

    public var body: some View {
        NotBuiltYet(app.name)
    }
}
