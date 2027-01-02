import InventarioCore
import SwiftUI

/// The operator's choices are local to this visit.
@Observable
final class VisitSettings {
    private var items = ListShape.list
    private var itemsInWideWindow = ListShape.tiles
    private var files = ListShape.tiles
    private var filesInWideWindow = ListShape.tiles
    var isGrouped = true
    var theme = AppTheme.system

    subscript(subject: ChosenShape.Subject, isWide isWide: Bool) -> ListShape {
        get { self[keyPath: Self.path(subject, isWide)] }
        set { self[keyPath: Self.path(subject, isWide)] = newValue }
    }

    private static func path(
        _ subject: ChosenShape.Subject, _ isWide: Bool
    ) -> ReferenceWritableKeyPath<VisitSettings, ListShape> {
        switch subject {
        case .items: isWide ? \.itemsInWideWindow : \.items
        case .files: isWide ? \.filesInWideWindow : \.files
        }
    }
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
