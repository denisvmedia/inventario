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

    /// Puts the complete file of each photo on the device, in red.
    private func store(_ photos: [ItemPhoto]) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 1440, height: 1440)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let file = renderer.jpegData(withCompressionQuality: 0.5) { context in
            UIColor.red.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for photo in photos { try file.write(to: folder.appending(path: "\(photo.id)-original")) }
    }

    /// Whether the middle of the strip is red on the screen.
    private var isRed: Bool {
        guard let strip = scrollView(in: window), let place = strip.superview?.convert(strip.center, to: window) else {
            return false
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let area = CGRect(x: place.x.rounded(), y: place.y.rounded(), width: 1, height: 1)
        let picture = UIGraphicsImageRenderer(bounds: area, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        var pixel: [UInt8] = [0, 0, 0, 0]
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        picture.cgImage.map { context?.draw($0, in: CGRect(x: 0, y: 0, width: 1, height: 1)) }
        return pixel[0] > 200 && pixel[1] < 60 && pixel[2] < 60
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
        for _ in 0..<100 where !isMet() { try await Task.sleep(for: .milliseconds(100)) }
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
        try await wait { isRed }
        try #require(isRed)
        let before = Self.memory

        for photo in photos {
            place.current = photo.id
            try await Task.sleep(for: .milliseconds(100))
            try await wait { isRed }
            #expect(isRed, "\(photo.id)")
        }

        #expect(Self.memory - before < 100)
        place.current = "p1"
        try await Task.sleep(for: .milliseconds(100))
        try await wait { isRed }
        #expect(isRed)
    }
}
