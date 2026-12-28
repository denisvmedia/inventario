import Foundation
import PDFKit
import Testing

@testable import InventarioApp
@testable import InventarioCore

struct PaperTests {
    private var file: URL { URL.temporaryDirectory.appending(path: UUID().uuidString + ".pdf") }

    @Test(arguments: LabelSheet.allCases)
    func skippedPositionsAndPaperSizeReachThePDF(sheet: LabelSheet) async throws {
        let file = file
        defer { try? FileManager.default.removeItem(at: file) }
        let labels = try ["First", "Second"].map { name in
            try PrintLabel(
                area: .sample(name, in: "city"), location: "City", inventory: .sample("home"),
                server: Endpoint("https://example.org/prefix")
            )
        }
        try await LabelPDF.write(labels, sheet: sheet, skip: sheet.capacity - 1, to: file)
        let document = try #require(PDFDocument(url: file))
        #expect(document.pageCount == 2)
        let first = try #require(document.page(at: 0))
        let page = first.bounds(for: .mediaBox)
        #expect(abs(page.width - sheet.page.width) < 1)
        #expect(abs(page.height - sheet.page.height) < 1)
        #expect(first.string?.contains("First") == true)
        #expect(document.page(at: 1)?.string?.contains("Second") == true)
        Testing.Attachment.record(try Data(contentsOf: file), named: "labels-\(sheet).pdf")
        let addresses = labels.map { $0.address.absoluteString }.joined(separator: "\n")
        Testing.Attachment.record(addresses, named: "addresses-\(sheet).txt")
    }

    @Test
    func itemsAndPhotosStayTogetherAndEachPageHasAFooter() async throws {
        let file = file
        defer { try? FileManager.default.removeItem(at: file) }
        let rows = (1...3).map { number in
            InsurancePDF.Row(
                name: "Bicycle \(number)", fields: [.init(.Paper.assetId, "A-000\(number)")],
                photos: [.sample(width: 20, height: 20)]
            )
        }
        let report = InsurancePDF(
            title: "Report", subtitle: "City", footer: "City · Inventario · Today", totals: [], items: rows,
            large: true
        )
        try await report.write(to: file)
        let document = try #require(PDFDocument(url: file))
        #expect(document.pageCount >= 2)
        var pages: [String] = []
        for index in 0..<document.pageCount {
            let text = try #require(document.page(at: index)?.string)
            #expect(text.contains("Inventario"))
            pages.append(text)
        }
        #expect(pages.first?.contains("Bicycle 2") == false)
        for number in 1...3 {
            #expect(pages.contains { $0.contains("Bicycle \(number)") && $0.contains("A-000\(number)") })
        }
    }

    @Test(arguments: [1, 12, 100, 3000])
    func picturesFitTheDocumentBudget(count: Int) {
        let side = ReportPictures.side(for: count)
        #expect(side * side * count <= 20_000_000)
    }
}
