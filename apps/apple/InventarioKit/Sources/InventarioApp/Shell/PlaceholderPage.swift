import SwiftUI

/// Stands in for a page that is not built yet, and tells a tester what comes here. Its texts are not translated,
/// because no release has them.
struct PlaceholderPage<Extra: View>: View {
    @Environment(\.depth) private var depth
    private let title: Text
    private let text: String
    private let symbol: String
    private let capability: String
    private let isModal: Bool
    private let extra: Extra

    /// `text` says in plain words what a person will do here. `capability` is the id of the capability in
    /// `apps/parity` that the page will fulfil. `extra` has the rows that work already.
    init(
        _ title: Text, symbol: String, _ text: String, capability: String, isModal: Bool = false,
        @ViewBuilder extra: () -> Extra = { EmptyView() }
    ) {
        self.title = title
        self.text = text
        self.symbol = symbol
        self.capability = capability
        self.isModal = isModal
        self.extra = extra()
    }

    var body: some View {
        List {
            PlaceholderNote(title, symbol: symbol, text, capability: capability)
            extra.listRowBackground(Color.brandSurface)
        }
        .scrollContentBackground(.hidden)
        .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
        .navigationTitle(title)
        .toolbarTitleDisplayMode(depth == 0 && !isModal ? .large : .inline)
    }
}

/// The words of a placeholder, as a row of a list.
struct PlaceholderNote: View {
    private let title: Text
    private let symbol: String
    private let text: String
    private let capability: String

    init(_ title: Text, symbol: String, _ text: String, capability: String) {
        self.title = title
        self.symbol = symbol
        self.text = text
        self.capability = capability
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(.tint).accessibilityHidden(true)
            title.font(.title2.bold())
            Text(verbatim: text)
            Text(verbatim: "Not built yet: \(capability)").font(.note).foregroundStyle(.brandMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("placeholder")
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

/// A placeholder in a sheet or in a cover, with the way back.
struct ModalPlaceholder: View {
    @Environment(\.dismiss) private var dismiss
    let title: Text
    let symbol: String
    let text: String
    let capability: String

    var body: some View {
        PlaceholderPage(title, symbol: symbol, text, capability: capability, isModal: true)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }.accessibilityIdentifier("close")
                }
            }
    }
}
