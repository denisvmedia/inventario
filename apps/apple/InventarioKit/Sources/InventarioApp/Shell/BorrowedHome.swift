import InventarioCore
import SwiftUI

/// The operator's choices are local to this visit.
@Observable
final class VisitSettings {
    var items = ListShape.list
    var files = ListShape.tiles
    var theme = AppTheme.system
}

/// The same inventory screens, with their own queue, notices and preferences.
package struct BorrowedHome: View {
    private let session: Borrowed
    @State private var banners = Banners()
    @State private var visit = VisitSettings()
    @State private var uploads: Uploads
    @State private var account: Account

    package init(_ session: Borrowed) {
        self.session = session
        _uploads = State(initialValue: Uploads(session.queue))
        _account = State(initialValue: session.account)
    }

    package var body: some View {
        HomeView(session.active, account: account, uploads: uploads) {}
            .environment(banners)
            .environment(visit)
            .preferredColorScheme(visit.theme.colorScheme)
            .modifier(BannerLayer(banners: banners))
            .modifier(UploadWork(uploads: uploads))
            .task {
                for await state in await session.connections.updates() {
                    guard case .active(let active) = state, let account = active.account else { return }
                    self.account = account
                }
            }
    }

    package static func loss(_ count: Int) -> LocalizedStringResource { .Shell.unsentFilesDeleted(count) }
}
