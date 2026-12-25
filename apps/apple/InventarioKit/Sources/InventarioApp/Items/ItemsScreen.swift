import SwiftUI

/// An item list: the root of the tab Items, and the items that a query finds.
struct ItemsScreen: View {
    @Environment(\.open) private var open
    @Environment(\.openItem) private var openItem
    @State private var text = ""
    @State private var isFiltering = false
    private let workspace: Workspace
    private let query: String

    init(_ workspace: Workspace, query: String = "") {
        self.workspace = workspace
        self.query = query
    }

    var body: some View {
        ListPage(
            query.isEmpty ? Text(.Shell.items) : Text(verbatim: "Examples"), text: $text,
            prompt: Text(verbatim: "Search \(Self.examples.count) examples"),
            filter: ListFilter(count: 0) { isFiltering = true }
        ) {
            List {
                PlaceholderNote(
                    Text(.Shell.items), symbol: "shippingbox",
                    "Here you will see your items. The rows below are made up. They show how a list scrolls and opens.",
                    capability: "items.list"
                )
                Section {
                    if query.isEmpty {
                        Button("Examples in a list of their own") { open(.items(query: "examples")) }
                            .accessibilityIdentifier("example-list")
                    }
                    ForEach(found, id: \.self, content: row)
                }
                .listRowBackground(Color.brandSurface)
            }
            .scrollContentBackground(.hidden)
            .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
            .refreshable { workspace.reload() }
        }
        .sheet(isPresented: $isFiltering) {
            NavigationStack {
                ModalPlaceholder(
                    title: Text(.Shell.filters), symbol: "line.3.horizontal.decrease",
                    text: "Here you will narrow the list by place, type, tag and more.", capability: "items.filters"
                )
            }
        }
    }

    private static let examples = (1...40).map { "Example \($0)" }

    private var found: [String] {
        text.isEmpty ? Self.examples : Self.examples.filter { $0.localizedStandardContains(text) }
    }

    private func row(_ example: String) -> some View {
        Button {
            open(.item(id: example))
        } label: {
            Label {
                Text(verbatim: example).foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading)
            } icon: {
                Image(systemName: "shippingbox")
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(openItem == example ? Color.accentColor.opacity(0.15) : Color.brandSurface)
        .accessibilityAddTraits(openItem == example ? .isSelected : [])
    }
}
