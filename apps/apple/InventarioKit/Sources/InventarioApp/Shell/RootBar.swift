import SwiftUI

extension View {
    /// A filter bar directly below the system's large title. On iOS 26 a second
    /// scroll edge above the filters blurs the title and subtitle at rest.
    /// On iOS 27, a tall bar can collapse a place's large subtitle even at the top of the list.
    @ViewBuilder func filtersBelowTitle<Bar: View>(
        asInset: Bool = false, @ViewBuilder _ bar: () -> Bar
    ) -> some View {
        if #available(iOS 27, *), !asInset {
            safeAreaBar(edge: .top, spacing: 0) { bar() }
        } else {
            safeAreaInset(edge: .top, spacing: 0) {
                bar().frame(maxWidth: .infinity).background { Color.brandBackground }
            }
        }
    }

    /// The bar at the root of a tab without a search field: the title, the account button, a button that adds something
    /// and a row below them.
    func rootBar(
        _ title: LocalizedStringResource, add: AnyView? = nil, below: AnyView? = nil
    ) -> some View {
        modifier(RootBar(title: title, add: add, below: below))
    }
}

/// The label of a button in the top row. The bar of a narrow window gives it its look, and a wide one has no such bar.
struct BarLabel: View {
    @Environment(\.frameLayout) private var layout
    private let title: LocalizedStringResource
    private let symbol: String

    init(_ title: LocalizedStringResource, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        let label = Label(title, systemImage: symbol)
        if layout.isWide { label.labelStyle(.iconOnly).barSymbol() } else { label }
    }
}

private struct RootBar: ViewModifier {
    @Environment(\.frameLayout) private var layout
    let title: LocalizedStringResource
    let add: AnyView?
    let below: AnyView?

    func body(content: Content) -> some View {
        if layout.isWide {
            WideRoot(
                title: Text(title), field: nil, filter: nil, add: add, pinned: below, selection: nil, content: content
            )
                .navigationTitle(Text(title))
                .toolbarVisibility(.hidden, for: .navigationBar)
        } else {
            narrow(content)
                .navigationTitle(Text(title))
                .toolbarTitleDisplayMode(.large)
                .toolbar {
                    // The glass of the bar is wider than the button, which has the same size on each tab.
                    ToolbarItem(placement: .topBarTrailing) {
                        AccountButton().glassEffect(.regular.interactive(), in: .circle)
                    }
                    .sharedBackgroundVisibility(.hidden)
                    if let add { ToolbarItem(placement: .topBarTrailing) { add } }
                }
        }
    }

    @ViewBuilder private func narrow(_ content: Content) -> some View {
        if let below { content.modifier(BelowBar()).filtersBelowTitle { below } } else { content }
    }
}
