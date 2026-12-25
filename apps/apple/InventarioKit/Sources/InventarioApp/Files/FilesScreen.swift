import SwiftUI

/// The root of the tab Files.
struct FilesScreen: View {
    @State private var text = ""
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
    }

    var body: some View {
        ListPage(Text(.Shell.files), text: $text, prompt: Text(verbatim: "Search files")) {
            List {
                PlaceholderNote(
                    Text(.Shell.files), symbol: "folder",
                    "Here you will find all photos and documents. The search has nothing to look through yet.",
                    capability: "filestab.list"
                )
            }
            .scrollContentBackground(.hidden)
            .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
            .refreshable { workspace.reload() }
        }
    }
}
