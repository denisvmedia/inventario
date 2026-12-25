import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because a list scrolls only in a window.
@MainActor
@Suite(.serialized)
struct ItemListTests {
    private let device = Device()
    private let service = StubItems()
    private let window: UIWindow
    private let workspace: Workspace
    private let home: Home
    private let cache: FileCache
    private let folder = URL.cachesDirectory.appending(path: "ItemListTests-\(UUID().uuidString)")

    init() async throws {
        let active = try await Connections.Active.sample()
        let inventories = StubInventories(.sample("home"))
        workspace = Workspace(
            .sample("home"), among: [.sample("home")], active: active, owner: try #require(active.owner),
            service: inventories
        )
        home = Home(active, account: try #require(active.account), service: inventories, folders: device.folders)
        // As much memory for pictures as on a device with 3 GB.
        cache = FileCache(in: folder, for: "home", from: active.connection, memory: 48 << 20)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        UserDefaults.standard.removeObject(forKey: ListShape.key)
    }

    /// Not the items of the app that runs around the tests. It draws its own ones.
    private func samples(_ count: Int, hasCovers: Bool = false) -> [ListedItem] {
        ListedItem.samples(count, prefix: "test-", hasCovers: hasCovers)
    }

    /// How often something of these items has been drawn.
    private var drawn: Int { DrawnItems.counts.reduce(0) { $0 + ($1.key.hasPrefix("test-") ? $1.value : 0) } }

    // MARK: - The window

    private func list(_ items: [ListedItem], clock: any Clock<Duration> = ContinuousClock()) -> ItemList {
        service.change { $0.items = items }
        return ItemList(in: workspace.inventory, service: service, clock: clock)
    }

    /// What stands next to the list.
    @Observable
    final class Side {
        var item: ListedItem.ID?
    }

    private struct Page: View {
        let list: ItemList
        let workspace: Workspace
        let size: CGSize
        let side: Side

        var body: some View {
            NavigationStack { ItemListPage(list: list, workspace: workspace) }
                .frame(width: side.item == nil ? nil : 356)
                .environment(\.frameLayout, FrameLayout(size: size, isNarrowed: side.item != nil))
                .environment(\.openItem, side.item)
        }
    }

    private let side = Side()

    /// Waits until the first rows are there.
    private func show(_ list: ItemList, _ size: CGSize = CGSize(width: 390, height: 800)) async throws {
        window.frame = CGRect(origin: .zero, size: size)
        let page = Page(list: list, workspace: workspace, size: size, side: side).files(cache).environment(home)
        window.rootViewController = UIHostingController(rootView: page)
        window.isHidden = false
        try await wait("no items") { list.catalog.rows != nil && !list.place.sight.items.isEmpty }
        try await rest()
    }

    private func close() {
        window.isHidden = true
        window.rootViewController = nil
        UserDefaults.standard.removeObject(forKey: ListShape.key)
        try? FileManager.default.removeItem(at: folder)
    }

    private func wait(_ what: Comment, until isMet: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(20)
        while !isMet() {
            try #require(ContinuousClock.now < end, what)
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func rest() async throws { try await Task.sleep(for: .milliseconds(400)) }

    private var scrollView: UIScrollView? {
        func search(_ view: UIView) -> UIScrollView? {
            if let view = view as? UIScrollView, view.contentSize.height > view.bounds.height { return view }
            return view.subviews.lazy.compactMap(search).first
        }
        return search(window)
    }

    /// Moves the list as a finger does, `step` points in each frame.
    private func scroll(by distance: CGFloat, step: CGFloat = 40) async throws {
        let view = try #require(scrollView)
        let end = view.contentOffset.y + distance
        while view.contentOffset.y < end {
            let last = view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height
            let next = min(view.contentOffset.y + step, end, last)
            guard next > view.contentOffset.y else { return }
            view.contentOffset.y = next
            try await Task.sleep(for: .milliseconds(8))
        }
    }

    /// Puts a picture on the device for each item that has a cover.
    private func storeCovers(of items: [ListedItem], _ size: CoverSize) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300), format: format)
            .jpegData(withCompressionQuality: 0.8) { context in
                UIColor.red.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
            }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in items.compactMap(\.cover?.fileID) {
            try picture.write(to: folder.appending(path: "\(file)-\(size.rawValue)"))
        }
    }

    /// The number of the first item in sight.
    private func firstInSight(_ list: ItemList) -> Int? {
        list.catalog.rows?.firstIndex { list.place.sight.items.contains($0.id) }
    }

    // MARK: - The place in the list

    @Test
    func theFirstItemStaysFirstInTheOtherForm() async throws {
        defer { close() }
        let list = list(samples(200))
        try await show(list)
        try await scroll(by: 3600)
        try await rest()
        let first = try #require(firstInSight(list))
        #expect(first > 40)

        for shape in [ListShape.tiles, .list] {
            UserDefaults.standard.set(shape.rawValue, forKey: ListShape.key)
            let kind: ListForm.Kind = shape == .tiles ? .tiles : .rows
            try await wait("no \(shape)") {
                list.place.sight.form?.kind == kind && !list.place.sight.items.isEmpty
            }
            try await rest()
            let now = try #require(firstInSight(list))
            // Three tiles are in a line, and a part of the first line can lie under the bar.
            #expect(abs(now - first) <= 3, "\(shape): \(now) instead of \(first)")
        }
    }

    @Test
    func theWideListComesBackWhereItWas() async throws {
        defer { close() }
        let list = list(samples(200))
        try await show(list, CGSize(width: 1024, height: 768))
        #expect(list.place.sight.form?.kind == .cards)
        try await scroll(by: 1500)
        try await rest()
        let offset = try #require(scrollView).contentOffset.y
        let first = try #require(firstInSight(list))

        side.item = "test-\(first + 4)"
        try await wait("no narrow list") { list.place.sight.form?.isNarrowed == true }
        try await rest()
        #expect(list.place.sight.items.contains("test-\(first + 4)"))

        side.item = nil
        try await wait("no wide list") { list.place.sight.form?.isNarrowed == false }
        try await rest()
        let now = try #require(scrollView).contentOffset.y
        #expect(abs(now - offset) < 2)
    }

    @Test(arguments: [ListShape.list, .tiles])
    func anotherQueryBeginsAtTheTop(shape: ListShape) async throws {
        defer { close() }
        UserDefaults.standard.set(shape.rawValue, forKey: ListShape.key)
        let list = list(samples(200))
        try await show(list)
        try await scroll(by: 2000)
        try await rest()
        #expect(try #require(firstInSight(list)) > 10)

        list.change { $0.search = "Item" }
        try await wait("the list stays") { list.catalog.query == list.query && firstInSight(list) == 0 }
    }

    @Test(arguments: [ListShape.list, .tiles])
    func aListOfAnEarlierStartComesBackAtItsItem(shape: ListShape) async throws {
        defer { close() }
        UserDefaults.standard.set(shape.rawValue, forKey: ListShape.key)
        service.change { $0.items = samples(200) }
        let kept = ItemList.Kept(query: CatalogQuery().text, pages: 3, item: "test-70")
        let list = ItemList(kept: kept, in: workspace.inventory, service: service)
        try await show(list)

        let first = try #require(firstInSight(list))
        #expect(abs(first - 70) <= 3, "\(first)")
    }

    // MARK: - The work while the list scrolls

    /// Each item is drawn when it comes into sight, and not again when a page arrives. In the first seconds of an app,
    /// SwiftUI does not compare the cells yet, and that takes longer on a busy machine. So the test takes the first
    /// part of the list for which this is true.
    @Test(arguments: [ListShape.list, .tiles])
    func scrollingDrawsEachItemOnce(shape: ListShape) async throws {
        defer { close() }
        UserDefaults.standard.set(shape.rawValue, forKey: ListShape.key)
        let list = list(samples(6000))
        try await show(list)

        var counts: [String] = []
        let end = ContinuousClock.now + .seconds(120)
        while ContinuousClock.now < end {
            let (first, pages) = (try #require(firstInSight(list)), list.catalog.pages)
            DrawnItems.counts = [:]
            try await scroll(by: 2500)
            try await rest()
            let passed = try #require(firstInSight(list)) - first
            try #require(passed > 25 && list.catalog.pages > pages)
            // The system draws a few that are not in sight yet.
            if drawn <= passed + 4 { return }
            counts.append("\(drawn) for \(passed)")
        }
        Issue.record("\(counts)")
    }

    @Test
    func aLongListKeepsFewPictures() async throws {
        defer { close() }
        UserDefaults.standard.set(ListShape.tiles.rawValue, forKey: ListShape.key)
        let items = samples(600, hasCovers: true)
        try storeCovers(of: items, .tile)
        let list = list(items)
        try await show(list)

        try await scroll(by: 20000, step: 60)
        try await rest()

        let kept = items.compactMap { $0.cover?.fileID }.compactMap { cache.cached($0, .tile) }
        let bytes = kept.reduce(0) { $0 + $1.bytesPerRow * $1.height }
        #expect(!kept.isEmpty)
        #expect(bytes <= 48 << 20)
    }
}
