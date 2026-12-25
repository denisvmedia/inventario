import InventarioCore
import SwiftUI

/// The administration of a server, for the operator who is signed in.
struct OfficeView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width
    @State private var model: OperatorModel
    private let active: Connections.Active
    private let account: Account
    private let signOut: () async throws -> Void

    init(_ active: Connections.Active, _ account: Account, signOut: @escaping () async throws -> Void) {
        _model = State(initialValue: OperatorModel(account) { try await active.connection.operatorProfile() })
        self.active = active
        self.account = account
        self.signOut = signOut
    }

    var body: some View {
        NavigationStack {
            OperatorPage(account, on: active.connection.endpoint, model: model, signOut: signOut)
                .navigationTitle(Text(.Office.office))
                .navigationBarTitleDisplayMode(hasRoomForLargeTitle ? .automatic : .inline)
        }
        .task(model.load)
    }

    /// In a wide window the rows are in the middle, and a large title would stay at the edge. In the largest text
    /// sizes, an iPhone would cut it.
    private var hasRoomForLargeTitle: Bool { width == .compact && !typeSize.isAccessibilitySize }
}
