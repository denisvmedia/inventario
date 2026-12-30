import SwiftUI
import Testing

@testable import InventarioApp
@testable import InventarioCore

/// Only a window lays a page out again when something on it changes.
@MainActor
struct PageColumnTests {
    @Test
    func photoRowsStaySquareAtTheAdaptiveColumnBoundary() {
        func size(_ count: Int, width: CGFloat, minimum: CGFloat = 132) -> CGSize {
            let grid = PhotoTileLayout(minimum: minimum) {
                ForEach(0..<count, id: \.self) { _ in Color.clear }
            }
            return UIHostingController(rootView: grid).sizeThatFits(in: CGSize(width: width, height: 3000))
        }
        #expect(size(0, width: 272).height == 0)
        #expect(size(1, width: 100).height == 100)
        #expect(size(2, width: 271).height == 550)
        #expect(size(2, width: 272).height == 132)
        #expect(size(5, width: 320).height == 484)
        #expect(size(5, width: 268, minimum: 84).height == 176)
    }

    @Test
    func aPairStacksBeforeItsLabelsWouldOverlap() {
        func size(_ kind: ItemPair.Kind, width: CGFloat) -> CGSize {
            let pair = ItemPair(kind: kind) {
                Color.clear.frame(width: 90, height: 22)
                Color.clear.frame(width: 70, height: 30)
            }
            return UIHostingController(rootView: pair).sizeThatFits(in: CGSize(width: width, height: 500))
        }
        #expect(size(.fact, width: 176).height == 30)
        #expect(size(.fact, width: 175).height == 54)
        #expect(size(.chips, width: 168).height == 30)
        #expect(size(.chips, width: 167).height == 60)
    }

    @Test
    func aLongFactCanTakeSeveralLines() async throws {
        let sample = try await SampleUploads(.network)
        let item = try Item.sample("1", ["serial_number": "Series 2025, edition 18, no. 789"])
        let fact = try #require(ItemFact.all(of: item, in: sample.workspace).first)
        func height(_ size: DynamicTypeSize) -> CGFloat {
            let row = ItemFactRow(fact: fact).environment(\.dynamicTypeSize, size)
            return UIHostingController(rootView: row).sizeThatFits(in: CGSize(width: 300, height: 3000)).height
        }
        #expect(height(.accessibility5) > height(.large))
    }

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

    @Test(.timeLimit(.minutes(5)), arguments: [false, true])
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
