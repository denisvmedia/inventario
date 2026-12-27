import SwiftUI
import Synchronization
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because only a window has rows that come into sight.
@MainActor
struct ActivityScreenTests {
    private let service = LongActivity()
    private let device = Device()

    /// The button for the account needs a home around the screen.
    private func show(_ workspace: Workspace) async throws -> HostedWindow {
        let home = try await device.home(StubInventories())
        return try HostedWindow(
            NavigationStack { ActivityScreen(workspace, service: service) }.environment(home)
        )
    }

    private func workspace() async throws -> Workspace {
        let active = try await Connections.Active.sample()
        return Workspace(
            .sample("home"), among: [], active: active, owner: try #require(active.owner), service: StubInventories()
        )
    }

    private func inventory(hiding sections: Set<InventorySection>) -> Inventory {
        Inventory(
            id: "home", slug: "home", name: "home", icon: "", description: "", currency: "EUR", role: .owner,
            hiddenSections: sections, isMigrating: false
        )
    }

    /// The list, once it has more rows than fit on the screen. The height of the others is a guess of the system, and it
    /// differs from one run to the next.
    private func scrollView(in view: UIView) -> UIScrollView? {
        let all = sequence(first: [view]) { views in
            let next = views.flatMap(\.subviews)
            return next.isEmpty ? nil : next
        }
        return all.joined().lazy.compactMap { $0 as? UIScrollView }.first { $0.contentSize.height > $0.bounds.height }
    }

    /// An inventory can have thousands of loans.
    @Test(.timeLimit(.minutes(5)))
    func theNextPageComesOnlyNearTheEnd() async throws {
        let window = try await show(try await workspace())
        defer { window.close() }
        try await wait { scrollView(in: window.window) != nil }
        // Even the screen of an iPad has no room for the last rows of a page.
        try await Task.sleep(for: .seconds(1))
        #expect(service.asked.count == 1)

        for _ in 0..<3 {
            let list = try #require(scrollView(in: window.window))
            list.setContentOffset(CGPoint(x: 0, y: list.contentSize.height - list.bounds.height), animated: false)
            try await Task.sleep(for: .milliseconds(300))
        }
        #expect(service.asked.count > 1)
        #expect(service.asked.map(\.page) == Array(1...service.asked.count))
    }

    /// The part goes away under the eyes of the person.
    @Test(.timeLimit(.minutes(5)))
    func aHiddenPartGivesWayToTheFirstOne() async throws {
        let workspace = try await workspace()
        let window = try await show(workspace)
        defer { window.close() }
        try await wait { service.asked.last?.part == .upcoming }

        workspace.update(inventory(hiding: [.upcoming]), among: [])
        try await wait { service.asked.last?.part == .loans }
        workspace.update(inventory(hiding: [.upcoming, .loans, .maintenance]), among: [])
        try await wait { service.asked.last?.part == .warranties }
    }
}

/// A server with lists of ten pages.
nonisolated private final class LongActivity: ActivityService {
    struct Request {
        let part: Activity
        let page: Int
    }

    private let requests = Mutex<[Request]>([])
    var asked: [Request] { requests.withLock { $0 } }

    func entries(
        of part: Activity, _ filter: String, in inventory: Inventory, page: Int
    ) async throws -> Page<ActivityEntry> {
        requests.withLock { $0.append(Request(part: part, page: page)) }
        let entries = try (0..<30).map { number in
            try ActivityEntry(.loans, [
                "id": .text("\(page)-\(number)"), "borrower_name": "Anna", "due_back_at": "2026-12-20",
                "commodity": ["id": "1", "name": "Drill"]
            ])
        }
        return Page(entries: entries, hasMore: page < 10)
    }
}
