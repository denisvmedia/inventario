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

    /// The bar at the root of a tab without a search field: the title and the account button.
    func rootBar(_ title: LocalizedStringResource) -> some View {
        navigationTitle(Text(title))
            .toolbarTitleDisplayMode(.large)
            .toolbar {
                // The glass of the bar is wider than the button, which has the same size on each tab.
                ToolbarItem(placement: .topBarTrailing) {
                    AccountButton().glassEffect(.regular.interactive(), in: .circle)
                }
                .sharedBackgroundVisibility(.hidden)
            }
    }
}
