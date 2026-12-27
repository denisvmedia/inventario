import SwiftUI
import Testing

@testable import InventarioApp
@testable import InventarioCore

/// Only a window lays a page out again when something on it changes.
@MainActor
struct PageColumnTests {
    @MainActor
    @Observable
    final class Stage {
        var files: [Upload] = []
        var height: CGFloat = 0
    }

    /// A row of a value with two lines, below the row of the uploads.
    private struct Page: View {
        let stage: Stage
        let uploads: Uploads
        let facts: [ItemFact]
        let isWide: Bool

        var body: some View {
            ScrollView {
                HStack(alignment: .top, spacing: 24) {
                    if isWide { PageColumn { Color.clear.frame(height: 200) } }
                    PageColumn {
                        if !stage.files.isEmpty { PageSection { UploadsRow(stage.files) } }
                        PageSection(.Item.itemFacts) {
                            ForEach(facts) { fact in
                                ItemFactRow(fact: fact)
                                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                                        stage.height = $0
                                    }
                            }
                        }
                    }
                }
            }
            .frame(width: 860)
            .task { await uploads.run() }
            .environment(uploads)
        }
    }

    @Test(.timeLimit(.minutes(1)), arguments: [false, true])
    func aRowThatAppearsTakesNoLinesFromTheOthers(isWide: Bool) async throws {
        let sample = try await SampleUploads(.network)
        let item = try Item.sample("1", ["serial_number": "S1", "extra_serial_numbers": ["S2"]])
        let facts = ItemFact.all(of: item, in: sample.workspace)
        #expect(facts.map(\.value) == ["S1\nS2"])
        let stage = Stage()
        let window = try HostedWindow(Page(stage: stage, uploads: sample.uploads, facts: facts, isWide: isWide))
        defer { window.close() }
        try await wait { stage.height > 0 }
        let height = stage.height

        await sample.send()
        try await wait { !sample.uploads.files(for: sample.target).isEmpty }
        stage.files = sample.uploads.files(for: sample.target)
        try await wait { sample.uploads.isInSight(sample.target) }
        try await Task.sleep(for: .milliseconds(500))
        #expect(stage.height == height)
    }
}
