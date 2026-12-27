import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// What the screens of the places do by themselves. Only a window runs the tasks of a view.
@MainActor
@Suite(.timeLimit(.minutes(2)))
struct PlaceViewTests {
    private let house = Location.sample("house", "House")
    private let cabin = Location.sample("cabin", "Cabin")
    private let kitchen = Area.sample("kitchen", in: "house", "Kitchen")

    private func see(_ comment: Comment, until isMet: () -> Bool) async throws {
        for _ in 0..<150 where !isMet() { try await Task.sleep(for: .milliseconds(100)) }
        #expect(isMet(), comment)
    }

    /// Loads the lists again for each version, as the frame of an inventory does.
    private struct Frame<Content: View>: View {
        let workspace: Workspace
        @ViewBuilder let content: Content

        var body: some View {
            NavigationStack { content }.task(id: workspace.version) { await workspace.loadLists() }
        }
    }

    /// A saved path can lead to it, for example after somebody else has deleted the place.
    @Test
    func thePageOfAMissingPlaceLooksOnceMore() async throws {
        let service = StubInventories([house], [])
        let workspace = try await Workspace.sample(service)
        let window = try HostedWindow(
            Frame(workspace: workspace) { PlaceScreen(workspace, kind: .area, id: "kitchen") }
        )
        defer { window.close() }

        try await see("The page does not look again") { workspace.version == 1 && workspace.placesVersion == 1 }
        try await Task.sleep(for: .milliseconds(500))
        #expect(workspace.version == 1)
    }

    @Test
    func aListOnTheScreenDropsTheFilterForADeletedPlace() async throws {
        let workspace = try await Workspace.with([house, cabin], [kitchen])
        // The account button is a part of the list.
        let device = Device()
        let home = try await device.home(StubInventories(.sample("home")))
        let list = ItemList(in: workspace.inventory, service: StubItems([.sample("1", area: "kitchen")]))
        list.change { $0.area = "kitchen" }
        let window = try HostedWindow(
            NavigationStack { ItemListPage(list: list, workspace: workspace) }.environment(home)
        )
        defer { window.close() }
        try await see("The list does not load") { list.catalog.rows?.count == 1 }
        #expect(list.query.area == "kitchen")

        workspace.places.delete(["kitchen"])

        try await see("The filter stays") { list.query.area.isEmpty }
    }
}
