import InventarioCore
import SwiftUI

/// The administration of a server, for the operator who is signed in.
struct OfficeView: View {
    @State private var model: OperatorModel
    private let active: Connections.Active
    private let account: Account
    private let signOut: () async throws -> Void

    init(_ active: Connections.Active, _ account: Account, signOut: @escaping () async throws -> Void) {
        _model = State(initialValue: OperatorModel(active.connection))
        self.active = active
        self.account = account
        self.signOut = signOut
    }

    var body: some View {
        NavigationStack {
            OperatorPage(account, on: active.connection.endpoint, model: model, signOut: signOut)
                .navigationTitle(Text(.Office.office))
        }
        .task(model.load)
    }
}
