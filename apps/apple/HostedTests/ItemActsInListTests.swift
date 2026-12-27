import SwiftUI
import Testing

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because only a window has views that come and go.
@MainActor
struct ItemActsInListTests {
    @Observable
    final class Page {
        var isShown = true
        var hasAppeared = false
        var item: ListedItem?
    }

    private struct Sample: View {
        @Bindable var page: Page
        let workspace: Workspace

        var body: some View {
            if page.isShown {
                Color.clear
                    .modifier(TrashFromList(item: $page.item, workspace: workspace))
                    .onAppear { page.hasAppeared = true }
            }
        }
    }

    /// The server of the sample does not exist.
    @Test(.timeLimit(.minutes(1)))
    func aFailureIsToldWhenTheListIsGone() async throws {
        let active = try await Connections.Active.sample()
        let workspace = Workspace(
            .sample("home"), among: [], active: active, owner: try #require(active.owner), service: StubInventories()
        )
        let (page, banners) = (Page(), Banners())
        let window = try HostedWindow(Sample(page: page, workspace: workspace).environment(banners))
        defer { window.close() }
        try await wait { page.hasAppeared }

        page.item = .sample("1")
        try await wait { page.item == nil }
        page.isShown = false

        try await wait { banners.current != nil }
        #expect(banners.current?.text.key == Failure.network.text.key)
    }
}
