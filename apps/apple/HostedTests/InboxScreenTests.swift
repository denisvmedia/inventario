import SwiftUI
import Synchronization
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because only a window has views that come into sight and go out of it.
@MainActor
struct InboxScreenTests {
    @Observable
    final class Stage {
        var phase = ScenePhase.active
        var isShown = true
    }

    private struct Sample: View {
        let stage: Stage
        let workspace: Workspace
        let service: BusyServer

        var body: some View {
            NavigationStack {
                if stage.isShown {
                    BatchScreen(workspace) {
                        BatchReview("s1", in: workspace, service: service, clock: QuickClock())
                    }
                }
            }
            .environment(\.scenePhase, stage.phase)
        }
    }

    private func workspace() async throws -> Workspace {
        let active = try await Connections.Active.sample()
        return Workspace(
            .sample("home"), among: [], active: active, owner: try #require(active.owner), service: StubInventories()
        )
    }

    /// The server works as long as the test runs.
    @Test(.timeLimit(.minutes(5)))
    func thePageAsksOnlyWhileThePersonSeesIt() async throws {
        let (stage, service) = (Stage(), BusyServer())
        let window = try HostedWindow(Sample(stage: stage, workspace: try await workspace(), service: service))
        defer { window.close() }
        try await wait { service.looks > 3 }

        stage.phase = .background
        try await expectSilence(of: service)

        stage.phase = .active
        let before = service.looks
        try await wait { service.looks > before + 3 }

        stage.isShown = false
        try await expectSilence(of: service)
    }

    private func expectSilence(of service: BusyServer) async throws {
        // A look can be under way.
        try await Task.sleep(for: .milliseconds(500))
        let looks = service.looks
        try await Task.sleep(for: .seconds(1))
        #expect(service.looks == looks)
    }

    /// An inventory can have thousands of drafts.
    @Test(.timeLimit(.minutes(5)))
    func theNextPageComesOnlyNearTheEnd() async throws {
        let service = LongInbox()
        let home = try await Device().home(StubInventories())
        let workspace = try await workspace()
        let window = try HostedWindow(
            NavigationStack { InboxScreen(workspace, service: service) }.environment(home)
        )
        defer { window.close() }
        try await wait { list(in: window.window) != nil }
        // Even the screen of an iPad has no room for the last rows of a page.
        try await Task.sleep(for: .seconds(1))
        #expect(service.pages == [1])
        #expect(workspace.inboxCount == 300)

        for _ in 0..<3 {
            let list = try #require(list(in: window.window))
            list.setContentOffset(CGPoint(x: 0, y: list.contentSize.height - list.bounds.height), animated: false)
            try await Task.sleep(for: .milliseconds(300))
        }
        #expect(service.pages.count > 1)
        #expect(service.pages == Array(1...service.pages.count))
    }

    /// The scroll view with the entries, once they are there. On an iPad they are in columns.
    private func list(in view: UIView) -> UIScrollView? {
        if let list = view as? UIScrollView, list.contentSize.height > max(800, list.bounds.height) { return list }
        return view.subviews.lazy.compactMap(list).first
    }
}

/// A clock on which every wait takes a moment.
private struct QuickClock: Clock {
    var now: ContinuousClock.Instant { .now }
    var minimumResolution: Duration { .zero }

    func sleep(until deadline: ContinuousClock.Instant, tolerance: Duration?) async throws {
        try await Task.sleep(for: .milliseconds(20))
    }
}

/// A server that never comes to an end with the files.
nonisolated private final class BusyServer: ScanReviewService {
    private let count = Mutex(0)
    var looks: Int { count.withLock { $0 } }

    func review(_ id: ScanReview.ID, in inventory: Inventory) async throws -> ScanReview {
        count.withLock { $0 += 1 }
        return try ScanReview(["data": ["id": .text(id), "attributes": ["state": "processing"]]])
    }

    func choose(
        _ candidate: ScanReview.Candidate.ID, _ isChosen: Bool, in review: ScanReview.ID, of inventory: Inventory
    ) async throws -> ScanReview.Candidate { throw Failure.unexpected }

    func createDrafts(from shown: ScanReview, in inventory: Inventory) async throws -> ScanReview {
        throw Failure.unexpected
    }
}

/// A server with an Inbox of ten pages.
nonisolated private final class LongInbox: InboxService {
    private let asked = Mutex<[Int]>([])
    var pages: [Int] { asked.withLock { $0 } }

    func inbox(of inventory: Inventory, _ reason: InboxReason, page: Int) async throws -> Page<InboxEntry> {
        asked.withLock { $0.append(page) }
        let entries = try (0..<30).map { number in
            try InboxEntry(["kind": "draft", "id": .text("\(page)-\(number)"), "title": "Drill"])
        }
        return Page(entries: entries, hasMore: page < 10, total: 300)
    }

    func discard(draft id: ItemDraft.ID, in inventory: Inventory) async throws { throw Failure.unexpected }
}
