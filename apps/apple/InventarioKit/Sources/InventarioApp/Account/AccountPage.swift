import InventarioCore
import SwiftUI

/// A page of the account: a list of what the server says. It loads when it opens, when the server is back and when the
/// person pulls it down.
struct AccountPage<Value: Sendable, Rows: View>: View {
    let title: LocalizedStringResource
    let workspace: Workspace
    let loader: PageLoader<Value>
    @ViewBuilder let rows: (Value) -> Rows

    var body: some View {
        List {
            if let failure = loader.failure {
                FailureRow(failure) { Task { await loader.load() } }
                    .listRowBackground(Color.brandSurface)
            }
            if let value = loader.value {
                rows(value).listRowBackground(Color.brandSurface)
            } else if loader.failure == nil {
                ProgressLine()
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .pageList(title)
        .refreshable { await loader.load() }
        .task(id: workspace.version) {
            await loader.load()
            if let failure = loader.failure { workspace.missed(failure) }
        }
    }
}
