import SwiftUI

/// The root of the tab Places.
struct PlacesScreen: View {
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
    }

    var body: some View {
        PlaceholderPage(
            Text(.Shell.places), symbol: "house", "Here you will see your locations and areas, and what is in them.",
            capability: "places.list"
        )
        .refreshable { workspace.reload() }
        .rootBar(.Shell.places)
    }
}
