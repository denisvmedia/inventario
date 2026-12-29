import SwiftUI
import Testing
import UIKit
import WebKit

@testable import InventarioApp

/// They run inside the app, because WebKit draws an office file only in a window. Its converter is in another process,
/// and the first file can take many seconds.
@MainActor
@Suite(.serialized)
struct OfficePageTests {
    private final class Told {
        var isDrawn = false
        var isRefused = false
        var hasEnded: Bool { isDrawn || isRefused }
    }

    private let folder = URL.temporaryDirectory.appending(path: "office-\(UUID().uuidString)")

    /// Shows a file until the page has said something, and gives the web view to `look`.
    private func show(
        _ content: Data, as name: String = "Letter.docx", _ look: (OfficeView) async throws -> Void = { _ in }
    ) async throws -> Told {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: name)
        try content.write(to: file)
        let told = Told()
        let window = try HostedWindow(OfficePage(
            file: file, title: "Letter", bottom: 0,
            drawn: { told.isDrawn = true }, refused: { told.isRefused = true }
        ))
        defer { window.close() }
        try await wait("The page says nothing") { told.hasEnded }
        try await look(try #require(Self.web(in: window.window)))
        return told
    }

    /// A busy runner needs long for the first file.
    private func wait(_ failure: Comment, until isMet: () async throws -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(90)
        while try await !isMet() {
            try #require(ContinuousClock.now < end, failure)
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    /// How far the darkest and the brightest part of a picture are from each other, on black.
    private static func contrast(of picture: UIImage) throws -> Int {
        let image = try #require(picture.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height)
        // Keep the bitmap storage borrowed through the draw, not just context creation.
        try pixels.withUnsafeMutableBytes { bytes in
            let bitmap = CGContext(
                data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
            let context = try #require(bitmap)
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return Int(pixels.max() ?? 0) - Int(pixels.min() ?? 0)
    }

    private static func web(in view: UIView) -> OfficeView? {
        view as? OfficeView ?? view.subviews.lazy.compactMap { web(in: $0) }.first
    }

    /// The name has letters that systems write in more than one way.
    @Test
    func aLetterIsDrawn() async throws {
        let told = try await show(OfficeSample.letter("Insurance"), as: "Pojištění kola, страховка.docx") { web in
            // Navigation can finish before the first nonblank frame from the preview process.
            // Keep the same contrast threshold. Propagate snapshot and bitmap errors immediately.
            try await wait("The letter never became visible") {
                let picture = try await web.takeSnapshot(configuration: nil)
                return try Self.contrast(of: picture) > 100
            }
            // The tabs of a table need it.
            #expect(web.configuration.defaultWebpagePreferences.allowsContentJavaScript)
        }
        #expect(told.isDrawn)
        #expect(!told.isRefused)
    }

    /// The owner of such an address would learn who opens the file and when. WebKit asks nobody for a table, but it
    /// does for a web page. So that one shows that the rule works.
    @Test(arguments: ["Table.xls", "Page.html"])
    func aFileLoadsNothingFromTheNetwork(name: String) async throws {
        let server = try await StubServer { _ in .status(404) }
        let page = """
            <html><body><p>Parts</p><img src="\(server.address)/picture.png">
            <link rel="stylesheet" href="\(server.address)/look.css"></body></html>
            """
        let told = try await show(Data(page.utf8), as: name) { _ in try await Task.sleep(for: .seconds(1)) }
        #expect(told.isDrawn)
        #expect(server.targets.isEmpty)
    }

    /// Excel opens such files, and some programs export them.
    @Test
    func aWebPageWithTheNameOfATableRunsNoScript() async throws {
        let page = """
            <html><body><p id="text">Parts</p>
            <script>document.getElementById("text").textContent = "Run"</script></body></html>
            """
        let told = try await show(Data(page.utf8), as: "Table.xls") { web in
            let text = try await web.evaluateJavaScript("document.getElementById('text').textContent") as? String
            #expect(text == "Parts")
        }
        #expect(told.isDrawn)
    }

    @Test
    func aDamagedFileIsRefused() async throws {
        let letter = OfficeSample.letter("Insurance")
        // The end is missing.
        #expect(try await show(letter.prefix(letter.count / 2)).isRefused)
        // An archive with something else.
        #expect(try await show(OfficeSample.zip(["hello.txt": "Hello"])).isRefused)
        #expect(try await show(OfficeSample.damaged, as: "Letter.doc").isRefused)
    }
}
