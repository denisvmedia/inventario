import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because only a window scrolls.
@MainActor
struct PhotoStripTests {
    @Observable
    final class Place {
        var current: ItemPhoto.ID?
        var photos: [ItemPhoto] = []
    }

    private struct Page: View {
        @Bindable var place: Place

        var body: some View {
            PhotoStrip(photos: place.photos, name: "Bicycle", current: $place.current, open: nil).frame(height: 200)
        }
    }

    private let place = Place()
    private let window: UIWindow
    private let folder = URL.cachesDirectory.appending(path: "PhotoStripTests-\(UUID().uuidString)")

    init() throws {
        let client = AppClient(app: AppInfo(infoDictionary: [:]), device: .iPhone, system: OperatingSystemVersion())
        let connection = Connection(to: try Endpoint("https://inventory.invalid"), on: .inventory, client: client)
        let cache = FileCache(in: folder, for: "home", from: connection, memory: 1 << 20)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 600)
        place.photos = try Self.photos(4)
        window.rootViewController = UIHostingController(rootView: Page(place: place).environment(\.files, cache))
        window.isHidden = false
    }

    private func end() {
        window.isHidden = true
        try? FileManager.default.removeItem(at: folder)
    }

    /// Photos without small pictures.
    private static func photos(_ count: Int) throws -> [ItemPhoto] {
        let files = try (1...count).map {
            try InventarioCore.Attachment(
                ["id": .text("p\($0)"), "attributes": ["mime_type": "image/jpeg", "title": "Photo"]]
            )
        }
        return ItemPhoto.all(nil, in: files)
    }

    /// The red, green and blue of a photo by its number. Each one has a color of its own, up to 32.
    private static func color(_ number: Int) -> [Int] { [number % 4, number / 4 % 4, number / 16].map { 40 + 70 * $0 } }

    private static var format: UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return format
    }

    /// Puts the complete file of each photo on the device, in the color of the photo.
    private func store(_ photos: [ItemPhoto]) throws {
        let size = CGSize(width: 1440, height: 1440)
        let renderer = UIGraphicsImageRenderer(size: size, format: Self.format)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (number, photo) in photos.enumerated() {
            let color = Self.color(number).map { CGFloat($0) / 255 }
            let file = renderer.jpegData(withCompressionQuality: 0.5) { context in
                UIColor(red: color[0], green: color[1], blue: color[2], alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            try file.write(to: folder.appending(path: "\(photo.id)-original"))
        }
    }

    /// The number of the photo in the middle of the strip, by its color on the screen. Nil for anything else.
    private var shown: Int? {
        guard let strip = scrollView(in: window), let place = strip.superview?.convert(strip.center, to: window) else {
            return nil
        }
        let area = CGRect(x: place.x.rounded(), y: place.y.rounded(), width: 1, height: 1)
        let picture = UIGraphicsImageRenderer(bounds: area, format: Self.format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        guard let image = picture.cgImage, let context = CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        defer { withExtendedLifetime(context) {} }
        let pixel = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: 3)
        return (0..<32).first { number in
            zip(Self.color(number), pixel).allSatisfy { abs($0 - Int($1)) < 25 }
        }
    }

    /// The memory of the app in MB.
    private static var memory: Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let size = Int(count)
        _ = withUnsafeMutablePointer(to: &info) { info in
            info.withMemoryRebound(to: integer_t.self, capacity: size) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return Int(info.phys_footprint >> 20)
    }

    private func wait(until isMet: () -> Bool) async throws {
        for _ in 0..<100 {
            if isMet() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Sample only after the strip reaches the page. Return the very pixel that satisfied the
    /// wait. Drawing the hierarchy another hundred times can stall the next scroll on a busy Mac.
    private func photoInSight(_ number: Int) async throws -> Int? {
        var observed: Int?
        try await wait {
            guard let strip = scrollView(in: window), strip.bounds.width > 0,
                  strip.contentOffset.x == CGFloat(number) * strip.bounds.width else { return false }
            observed = shown
            return observed == number
        }
        return observed
    }

    private func scrollView(in view: UIView) -> UIScrollView? {
        view as? UIScrollView ?? view.subviews.lazy.compactMap(scrollView).first
    }

    private func strip() async throws -> UIScrollView {
        try await wait { scrollView(in: window).map { $0.contentSize.width > 1000 } ?? false }
        return try #require(scrollView(in: window))
    }

    /// The viewer writes down the photo in sight. When it closes, the page shows this photo.
    @Test
    func theStripFollowsTheViewer() async throws {
        defer { end() }
        let strip = try await strip()
        #expect(strip.contentOffset.x == 0)

        place.current = "p3"

        try await wait { strip.contentOffset.x == 2 * strip.bounds.width }
        #expect(strip.contentOffset.x == 2 * strip.bounds.width)
    }

    @Test
    func anotherWidthKeepsThePhoto() async throws {
        defer { end() }
        let strip = try await strip()
        place.current = "p3"
        try await wait { strip.contentOffset.x == 2 * strip.bounds.width }

        window.frame.size.width = 700

        try await wait { strip.bounds.width == 700 && strip.contentOffset.x == 1400 }
        #expect(strip.contentOffset.x == 1400)
        #expect(place.current == "p3")
    }

    /// Somebody else can delete the photo that is in sight.
    @Test
    func aPhotoThatIsGoneLeavesAnother() async throws {
        defer { end() }
        let strip = try await strip()
        place.current = "p4"
        try await wait { strip.contentOffset.x == 3 * strip.bounds.width }

        place.photos.removeLast()
        try await Task.sleep(for: .seconds(1))
        #expect(strip.contentOffset.x <= 2 * strip.bounds.width)

        place.current = "p4"
        try await Task.sleep(for: .seconds(1))
        place.photos = []
        try await Task.sleep(for: .seconds(1))
        #expect(scrollView(in: window) != nil)
    }

    /// A sharp picture takes 8 MB here. iOS 26 keeps the state and the body of every photo that the strip has shown.
    @Test
    func onlyThePhotoInSightIsInMemory() async throws {
        defer { end() }
        let photos = try Self.photos(30)
        try store(photos)
        place.photos = photos
        let first = try await photoInSight(0)
        try #require(first == 0)
        let before = Self.memory

        for (number, photo) in photos.enumerated() {
            place.current = photo.id
            let observed = try await photoInSight(number)
            #expect(observed == number, "Photo \(photo.id)")
        }

        #expect(Self.memory - before < 100)
        place.current = "p1"
        let returned = try await photoInSight(0)
        #expect(returned == 0)
    }
}
