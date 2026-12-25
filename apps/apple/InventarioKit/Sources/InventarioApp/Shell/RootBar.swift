import SwiftUI

extension View {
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
