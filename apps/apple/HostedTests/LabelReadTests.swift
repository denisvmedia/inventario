import PDFKit
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Scan pictures of the last label on a sheet and the first on the next, through the photo picker path.
@Suite(.serialized, .timeLimit(.minutes(5)))
@MainActor
struct LabelReadTests {
    @Test(arguments: LabelSheet.allCases)
    func aPictureOfAPDFLabelOpensItsItemOrArea(_ sheet: LabelSheet) async throws {
        let workspace = try await Workspace.sample()
        let server = workspace.connection.endpoint
        let inventory = workspace.inventory
        let item = try Item.sample("01234567-89ab-cdef-0123-456789abcdef")
        let area = Area.sample("abcdef01-2345-6789-abcd-ef0123456789", in: "city", "Kuchyň")
        let labels = try [
            PrintLabel(item: item, inventory: inventory, server: server),
            PrintLabel(area: area, location: "City", inventory: inventory, server: server)
        ]
        let targets: [ItemLabel.Target] = [.item(item.id), .area(area.id)]
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        try await LabelPDF.write(labels, sheet: sheet, skip: sheet.capacity - 1, to: file)
        let document = try #require(PDFDocument(url: file))
        #expect(document.pageCount == targets.count)
        for (index, target) in targets.enumerated() {
            let page = try #require(document.page(at: index))
            let photo = URL.temporaryDirectory.appending(path: UUID().uuidString + ".png")
            defer { try? FileManager.default.removeItem(at: photo) }
            try picture(of: page).write(to: photo)
            let bench = CameraBench()
            let model = CameraModel(
                .label, limit: 1, device: bench.device, folder: bench.folder, label: workspace.target(ofLabel:)
            )
            model.read { photo }
            try await wait { !model.isEnding }
            #expect(model.end?.label == target, "The camera says: \(String(describing: model.problem.value))")
            #expect(!FileManager.default.fileExists(atPath: photo.path))
        }
    }

    /// Render at 216 dpi regardless of the screen scale.
    private func picture(of page: PDFPage) throws -> Data {
        let bounds = page.bounds(for: .mediaBox)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        let bitmap = UIGraphicsImageRenderer(size: bounds.size, format: format).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(UIColor.white.cgColor)
            context.fill(bounds)
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            page.draw(with: .mediaBox, to: context)
        }
        return try #require(bitmap.pngData())
    }
}
