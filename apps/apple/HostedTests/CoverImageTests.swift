import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because a list scrolls only in a window. All pictures are on the device already, so no server
/// is asked.
@MainActor
struct CoverImageTests {
    private final class Weak {
        weak var picture: CGImage?

        init(_ picture: CGImage?) { self.picture = picture }
    }

    @Observable
    final class Position {
        var row = 0
    }

    private struct Rows: View {
        let covers: [ItemCover]
        let position: Position

        var body: some View {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(covers, id: \.fileID) { cover in
                            CoverImage(cover, size: .row, symbol: "shippingbox").frame(height: 60).id(cover.fileID)
                        }
                    }
                }
                .onChange(of: position.row) { reader.scrollTo(covers[position.row].fileID, anchor: .top) }
            }
        }
    }

    private let folder = URL.cachesDirectory.appending(path: "CoverImageTests-\(UUID().uuidString)")
    private let cache: FileCache

    init() throws {
        let client = AppClient(app: AppInfo(infoDictionary: [:]), device: .iPhone, system: OperatingSystemVersion())
        let connection = Connection(to: try Endpoint("https://inventory.invalid"), on: .inventory, client: client)
        cache = FileCache(in: folder, for: "home", from: connection, memory: 256 << 20)
    }

    private func cover(_ fileID: String) -> ItemCover { ItemCover(fileID: fileID, thumbnails: nil) }

    /// Puts a red picture on the device.
    private func store(_ fileID: String, _ size: CoverSize = .row) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 150, height: 100), format: format).jpegData(
            withCompressionQuality: 0.9
        ) { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 150, height: 100))
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try picture.write(to: folder.appending(path: "\(fileID)-\(size.rawValue)"))
    }

    private func wait(_ message: @autoclosure () -> String, _ isMet: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(20)
        while !isMet() {
            try #require(ContinuousClock.now < end, "\(message())")
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Whether the middle of a view is red when it is drawn for the first time.
    private func startsRed(_ view: some View) throws -> Bool {
        let renderer = ImageRenderer(content: view.environment(\.files, cache).frame(width: 60, height: 60))
        return Self.isRed(try #require(renderer.cgImage))
    }

    @Test
    func aPictureInMemoryIsThereInTheFirstFrame() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try store("photo", .detail)
        #expect(try !startsRed(CoverImage(cover("photo"), size: .row, symbol: "shippingbox")))

        _ = try await cache.picture(of: cover("photo"), .detail)

        // The size that is there stands in for the one that is not.
        #expect(try startsRed(CoverImage(cover("photo"), size: .row, symbol: "shippingbox")))
        #expect(try !startsRed(CoverImage(cover("other"), size: .row, symbol: "shippingbox")))
        #expect(try !startsRed(CoverImage(nil, size: .row, symbol: "shippingbox")))
    }

    @Test
    func aLongListHoldsOnlyThePicturesOnTheScreen() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let covers = (0..<150).map { cover("photo-\($0)") }
        for cover in covers { try store(cover.fileID) }
        let position = Position()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        window.frame = CGRect(x: 0, y: 0, width: 300, height: 600)
        window.rootViewController = UIHostingController(rootView: Rows(covers: covers, position: position).files(cache))
        window.isHidden = false

        for row in stride(from: 0, to: covers.count, by: 5) {
            position.row = row
            try await wait("Row \(row) has no picture") {
                covers[row..<row + 5].allSatisfy { cache.cached($0.fileID, .row) != nil }
            }
        }
        let pictures = covers.map { Weak(cache.cached($0.fileID, .row)) }
        #expect(pictures.count { $0.picture != nil } == covers.count)
        // The memory of the cache is empty then, and only the views hold pictures.
        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)

        try await wait("\(pictures.count { $0.picture != nil }) pictures are still held") {
            pictures.count { $0.picture != nil } < 40
        }
        #expect(pictures[145].picture != nil)

        position.row = 0
        try await wait("The first row has no picture") { Self.isRed(window) }
    }

    /// Whether the middle of the first row is red on the screen.
    private static func isRed(_ window: UIWindow) -> Bool {
        let area = CGRect(x: window.bounds.midX, y: window.safeAreaInsets.top + 30, width: 1, height: 1)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(bounds: area, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        return picture.cgImage.flatMap(isRed) ?? false
    }

    private static func isRed(_ picture: CGImage) -> Bool {
        var pixel: [UInt8] = [0, 0, 0, 0]
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        context?.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel[0] > 200 && pixel[1] < 60 && pixel[2] < 60
    }
}
