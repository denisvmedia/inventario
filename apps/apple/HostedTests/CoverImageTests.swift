import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because a list scrolls only in a window. All pictures are on the device already, so no server
/// is asked.
///
/// One after the other, because a warning about the memory reaches the caches of all tests.
@MainActor
@Suite(.serialized)
struct CoverImageTests {
    private final class Weak {
        weak var picture: CGImage?

        init(_ picture: CGImage?) { self.picture = picture }
    }

    private struct Rows: View {
        static let height: CGFloat = 60
        let covers: [ItemCover]

        var body: some View {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(covers, id: \.fileID) { cover in
                        CoverImage(cover, size: .row, symbol: "shippingbox").frame(height: Self.height)
                    }
                }
            }
        }
    }

    private func list(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height { return scroll }
        return view.subviews.lazy.compactMap(list).first
    }

    private let folder = URL.cachesDirectory.appending(path: "CoverImageTests-\(UUID().uuidString)")
    private let cache: FileCache

    init() throws {
        let client = AppClient(app: AppInfo(infoDictionary: [:]), device: .iPhone, system: OperatingSystemVersion())
        let connection = Connection(to: try Endpoint("https://inventory.invalid"), on: .inventory, client: client)
        cache = FileCache(in: folder, for: "home", from: connection, memory: 256 << 20)
    }

    private func cover(_ fileID: String) -> ItemCover { ItemCover(fileID: fileID, thumbnails: nil) }

    /// Puts a picture on the device.
    private func store(_ fileID: String, _ size: CoverSize = .row, _ color: UIColor = .red) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 150, height: 100), format: format).jpegData(
            withCompressionQuality: 0.9
        ) { context in
            color.setFill()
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
        // The simulator can time out resolving ImageRenderer.cgImage on a busy runner. Draw
        // the first frame directly into a bitmap. Waiting for a redraw would hide a flicker.
        let context = try #require(Self.bitmap(side: 60))
        var drawn = false
        renderer.render(rasterizationScale: 1) { _, draw in
            draw(context)
            drawn = true
        }
        try #require(drawn)
        return Self.center(of: context) == .red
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
        for cover in covers.dropFirst() { try store(cover.fileID) }
        try store(covers[0].fileID, .row, .blue)
        let window = try show(Rows(covers: covers))
        defer { window.isHidden = true }
        try await wait("The rows did not appear") { list(in: window) != nil }
        let scroll = try #require(list(in: window))

        // A prefetched picture can enter the cache before SwiftUI delivers the next
        // scroll request. Move the actual list and require the target rows to be
        // on screen as well as cached before moving on.
        for row in stride(from: 0, to: covers.count, by: 5) {
            let top = CGFloat(row) * Rows.height
            let bottom = top + 5 * Rows.height
            let last = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
            scroll.contentOffset.y = min(top - scroll.adjustedContentInset.top, last)
            try await wait("Row \(row) has no picture at \(scroll.contentOffset.y)") {
                let visible = scroll.bounds.inset(by: scroll.adjustedContentInset)
                return visible.minY <= top + 1 && visible.maxY >= bottom - 1
                    && covers[row..<row + 5].allSatisfy { cache.cached($0.fileID, .row) != nil }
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

        scroll.contentOffset.y = -scroll.adjustedContentInset.top
        try await wait("The first row has no picture") { Self.color(of: window) == .blue }
    }

    @Test
    func aPictureInAnotherSizeStaysWhenTheMemoryRunsLow() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try store("photo", .detail)
        _ = try await cache.picture(of: cover("photo"), .detail)
        // The server is not there, so the right size never comes.
        let window = try show(CoverImage(cover("photo"), size: .row, symbol: "shippingbox"))
        defer { window.isHidden = true }
        try await wait("There is no picture") { Self.color(of: window) == .red }
        // The first frame has the picture of the cache, and the view takes it over right after that.
        try await Task.sleep(for: .milliseconds(200))

        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        try await wait("The cache still has the picture") { cache.cached("photo", .row) == nil }
        window.frame.size.height = 500
        window.layoutIfNeeded()

        #expect(Self.color(of: window, afterUpdates: true) == .red)
    }

    private func show(_ view: some View) throws -> UIWindow {
        let window = try HostedWindow(view.files(cache)).window
        window.frame = CGRect(x: 0, y: 0, width: 300, height: 600)
        return window
    }

    private enum Color { case red, blue }

    /// The color in the middle of the first row on the screen.
    private static func color(of window: UIWindow, afterUpdates: Bool = false) -> Color? {
        let area = CGRect(x: window.bounds.midX, y: window.safeAreaInsets.top + 30, width: 1, height: 1)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(bounds: area, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: afterUpdates)
        }
        return picture.cgImage.flatMap(color)
    }

    private static func color(of picture: CGImage) -> Color? {
        guard let context = bitmap(side: 1) else { return nil }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return center(of: context)
    }

    private static func bitmap(side: Int) -> CGContext? {
        CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    private static func center(of context: CGContext) -> Color? {
        guard let data = context.data else { return nil }
        defer { withExtendedLifetime(context) {} }
        let offset = context.height / 2 * context.bytesPerRow + context.width / 2 * 4
        let pixel = data.advanced(by: offset).assumingMemoryBound(to: UInt8.self)
        return switch (pixel[0], pixel[1], pixel[2]) {
        case (201..., ..<60, ..<60): .red
        case (..<60, ..<60, 201...): .blue
        default: nil
        }
    }
}
