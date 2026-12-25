import SwiftUI

extension View {
    /// The bar at the root of a tab without a search field: the title and the account button.
    func rootBar(_ title: LocalizedStringResource) -> some View {
        navigationTitle(Text(title))
            .toolbarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { AccountButton() }
            }
    }
}
