import InventarioCore
import SwiftUI

/// A location or an area.
struct PlaceScreen: View {
    @Environment(\.open) private var open
    @State private var made = Once<PlacePage>()
    private let workspace: Workspace
    private let kind: PlaceKind
    private let id: String

    init(_ workspace: Workspace, kind: PlaceKind, id: String) {
        self.workspace = workspace
        self.kind = kind
        self.id = id
    }

    var body: some View {
        let page = made.value(makePage)
        let presence = page.presence(in: workspace)
        Group {
            switch presence {
            case .here(let look): PlaceContent(page: page, look: look, workspace: workspace)
            case .loading: waiting { ProgressLine() }
            case .failed(let failure): waiting { FailureRow(failure) { workspace.reload() } }
            case .gone: GonePlace()
            }
        }
        .task(id: workspace.placesVersion) { page.check(workspace) }
        .task(id: workspace.version) { await workspace.places.loadTotals(workspace) }
        .navigationBarTitleDisplayMode(.large)
    }

    private func makePage() -> PlacePage {
        let page = PlacePage(kind, id, kept: open.kept, in: workspace)
        open.keep(page)
        return page
    }

    private func waiting(@ViewBuilder _ content: () -> some View) -> some View {
        ZStack {
            Color.brandBackground.ignoresSafeArea()
            content()
        }
    }
}

/// A place that somebody has deleted, or that the person may no longer see.
private struct GonePlace: View {
    @Environment(\.close) private var close

    var body: some View {
        ContentUnavailableView {
            Label { Text(.Places.placeGone) } icon: { Image(systemName: "questionmark.folder") }
        } actions: {
            Button(.Common.back) { close() }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("leave-gone")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
    }
}
