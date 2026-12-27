import SwiftUI
import UIKit

@testable import InventarioApp
@testable import InventarioCore

extension ItemListTests {
    enum Cover {
        case page, tab
    }

    /// What is around the list.
    @Observable
    final class Surroundings {
        @ObservationIgnored var window: UIWindow?
        /// The item next to the list.
        var item: ListedItem.ID?
        /// How much later than the width the form for it comes.
        @ObservationIgnored var delay: Duration?
        /// What the list lies under.
        var cover: Cover?
    }

    struct Page: View {
        /// As in the app, the list gets another width first, and the form for it one step later.
        @State private var size = CGSize.zero
        let list: ItemList
        let workspace: Workspace
        let around: Surroundings

        var body: some View {
            TabView(selection: Binding { around.cover == .tab } set: { _ in }) {
                Tab(value: false) { stack } label: { Text(verbatim: "List") }
                Tab(value: true) { Color.blue } label: { Text(verbatim: "Other") }
            }
            .toolbarVisibility(.hidden, for: .tabBar)
            .onGeometryChange(for: CGSize.self, of: \.size) { next in
                guard let delay = around.delay else { return size = next }
                Task {
                    try? await Task.sleep(for: delay)
                    size = next
                }
            }
        }

        private var stack: some View {
            NavigationStack {
                ItemListPage(list: list, workspace: workspace)
                    .navigationDestination(isPresented: Binding { around.cover == .page } set: { _ in }) { Color.green }
            }
            .frame(width: around.item == nil ? nil : 356)
            .environment(\.frameLayout, FrameLayout(size: size, isNarrowed: around.item != nil))
            .environment(\.openItem, around.item)
        }
    }
}
