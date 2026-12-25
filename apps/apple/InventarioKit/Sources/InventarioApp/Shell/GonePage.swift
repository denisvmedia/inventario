import InventarioCore
import SwiftUI

/// A page about something that is no longer there: somebody has deleted it, or the person may no longer see it. A
/// saved path can lead to it, too. A screen shows this for `Failure.missing`.
struct GonePage: View {
    @Environment(\.close) private var close

    var body: some View {
        ContentUnavailableView {
            Label { Text(.Common.errorMissing) } icon: { Image(systemName: "questionmark.folder") }
        } actions: {
            Button(.Common.back) { close() }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("leave-gone")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
    }
}
