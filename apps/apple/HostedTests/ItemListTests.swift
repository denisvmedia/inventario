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

    private let around = Surroundings()

    /// Waits until the first rows are there.
    private func show(_ list: ItemList, _ size: CGSize = CGSize(width: 390, height: 800)) async throws {
        hide()
        around.window = try HostedWindow(
            Page(list: list, workspace: workspace, around: around).files(cache).environment(home)
        ).window
        resize(to: size)
        try await wait("no items") { list.catalog.rows != nil && !list.place.sight.items.isEmpty }
        try await rest()
    }

    private func resize(to size: CGSize) {
        around.window?.frame = CGRect(origin: .zero, size: size)
    }

    private func hide() {
        around.window?.isHidden = true
        around.window?.rootViewController = nil
    }

    private func close() {
        hide()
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

    /// Waits until items are in sight and stay the same for a while. With a new form, a busy machine needs longer for
    /// this than `rest()`.
    private func settle(_ list: ItemList) async throws {
        let end = ContinuousClock.now + .seconds(20)
        var last: Set<ListedItem.ID> = []
        while true {
            try await rest()
            let shown = list.place.sight.shown
            if !shown.isEmpty, shown == last { return }
            try #require(ContinuousClock.now < end, "the list does not come to rest: \(shown.count) items")
            last = shown
        }
    }

    private var scrollView: UIScrollView? {
        func search(_ view: UIView) -> UIScrollView? {
            if let view = view as? UIScrollView, view.contentSize.height > view.bounds.height { return view }
            return view.subviews.lazy.compactMap(search).first
        }
        return around.window.flatMap(search)
    }

    /// The system asks before it starts a two-finger selection. Only a writer has the binding for it.
    @Test(arguments: [Role.owner, .viewer])
    func aViewerCannotBeginASelection(role: Role) async throws {
        defer { close() }
        workspace.update(.sample("home", role: role), among: [.sample("home", role: role)])
        try await show(list(samples(35)))
        let rows = try #require(scrollView as? UICollectionView)
        let row = IndexPath(item: 1, section: 1)
        let begins = rows.delegate?.collectionView?(rows, shouldBeginMultipleSelectionInteractionAt: row) ?? false
        #expect(begins == role.canWrite)
    }

    /// Moves the list as a finger does, `step` points in each frame.
    private func scroll(by distance: CGFloat, step: CGFloat = 40) async throws {
        let view = try #require(scrollView)
        let end = view.contentOffset.y + distance
        while view.contentOffset.y < end {
            let start = view.contentOffset.y
            let last = view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height
            view.contentOffset.y = min(start + step, end, last)
            try await Task.sleep(for: .milliseconds(8))
            // At its end the list goes back.
            guard view.contentOffset.y > start else { return }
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

    /// The number of the first item that a person sees. For the `List` of iOS 26, the rows under the bar are in sight,
    /// too.
    private func firstInSight(_ list: ItemList) -> Int? {
        if let rows = scrollView as? UICollectionView {
            let top = rows.contentOffset.y + rows.adjustedContentInset.top
            let path = rows.indexPathForItem(at: CGPoint(x: rows.bounds.midX, y: top + 0.3 * ItemRow.height))
            return path.map { $0.section == 0 ? 0 : $0.item }
        }
        return list.catalog.rows?.firstIndex { list.place.sight.shown.contains($0.id) }
    }
}

// MARK: - The place in the list

extension ItemListTests {
    @Test
    func theFirstItemStaysFirstInTheOtherForm() async throws {
        defer { close() }
        let list = list(samples(200))
        try await show(list)
        try await scroll(by: 3600)
        try await rest()
        let first = try #require(firstInSight(list))
        #expect(first > 40)

        for shape in [ListShape.tiles, .list, .tiles, .list] {
            UserDefaults.standard.set(shape.rawValue, forKey: ListShape.key)
            let kind: ListForm.Kind = shape == .tiles ? .tiles : .rows
            try await wait("no \(shape)") {
                list.place.sight.form?.kind == kind && !list.place.sight.items.isEmpty
            }
            try await rest()
            let now = try #require(firstInSight(list))
            // Three tiles are in a line.
            #expect(now == (shape == .tiles ? first / 3 * 3 : first), "\(shape): \(now) instead of \(first)")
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

        around.item = "test-\(first + 4)"
        try await wait("no narrow list") { list.place.sight.form?.isNarrowed == true }
        try await rest()
        #expect(list.place.sight.shown.contains("test-\(first + 4)"))

        around.item = nil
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

    /// The cells leave the sight then, also when the app ends before the list comes back.
    @Test(arguments: [ListShape.list, .tiles], [Cover.page, .tab])
    func aCoveredListKeepsItsPlace(shape: ListShape, cover: Cover) async throws {
        defer { close() }
        UserDefaults.standard.set(shape.rawValue, forKey: ListShape.key)
        let list = list(samples(200))
        try await show(list)
        // The first row is only partly in sight.
        try await scroll(by: 3030)
        try await rest()
        let offset = try #require(scrollView).contentOffset.y
        let item = try #require(ItemList.kept(list.kept)?.item)

        for _ in 0..<2 {
            around.cover = cover
            try await wait("the list is not covered") { scrollView == nil }
            try await rest()
            #expect(ItemList.kept(list.kept)?.item == item)

            around.cover = nil
            try await wait("the list does not come back") { scrollView != nil }
            try await rest()
            #expect(abs(try #require(scrollView).contentOffset.y - offset) < 1)
            #expect(ItemList.kept(list.kept)?.item == item)
        }
    }

    /// Tiles grow and shrink with each point of the width. Only another number of them in a line makes a new grid.
    @Test
    func tilesStayWhereTheyAreInAWindowThatChangesItsWidth() async throws {
        defer { close() }
        UserDefaults.standard.set(ListShape.tiles.rawValue, forKey: ListShape.key)
        let list = list(samples(300))
        try await show(list, CGSize(width: 1000, height: 800))
        try await scroll(by: 6000)
        try await rest()
        let first = try #require(firstInSight(list))
        #expect(first > 100)

        var grids = [ObjectIdentifier(list.place.sight)]
        var columns = [try #require(list.place.sight.form?.columns)]
        for width in Array(stride(from: 996, to: 700, by: -4)) + Array(stride(from: 700, through: 1000, by: 4)) {
            resize(to: CGSize(width: width, height: 800))
            try await Task.sleep(for: .milliseconds(20))
            let sight = list.place.sight
            if grids.last != ObjectIdentifier(sight) { grids.append(ObjectIdentifier(sight)) }
            if columns.last != sight.form?.columns { columns.append(try #require(sight.form?.columns)) }
            guard width.isMultiple(of: 100) else { continue }
            try await rest()
            let now = try #require(firstInSight(list))
            let line = columns[columns.count - 1]
            #expect(now == first / line * line, "\(width) wide: \(now) instead of \(first)")
        }
        #expect(columns.count > 2)
        #expect(grids.count == columns.count)
    }

    /// A device that turns, or a window that fills the screen at once. Each time a person has scrolled before. On a
    /// slow device, the form for the new width comes later than the width.
    @Test(arguments: [nil, Duration.milliseconds(300)])
    func tilesStayWhereTheyAreWhenTheWidthJumps(delay: Duration?) async throws {
        defer { close() }
        around.delay = delay
        UserDefaults.standard.set(ListShape.tiles.rawValue, forKey: ListShape.key)
        let list = list(samples(600))
        try await show(list, CGSize(width: 1024, height: 800))
        try await scroll(by: 5000)
        for width in [768, 1024, 390, 1000, 640, 1366, 1000] {
            try await scroll(by: 300)
            list.place.hold(nil)
            try await rest()
            let first = try #require(firstInSight(list))
            #expect(first > 80)

            resize(to: CGSize(width: width, height: 800))
            try await settle(list)
            let now = try #require(firstInSight(list))
            let line = try #require(list.place.sight.form?.columns)
            #expect(now == first / line * line, "\(width) wide: \(now) instead of \(first)")
        }
    }
}

// MARK: - More of the list

extension ItemListTests {
    @Test
    func aPageThatHasFailedWithoutANetworkComesBackWithIt() async throws {
        defer { close() }
        let list = list(samples(100))
        try await show(list)
        service.change { $0.failure = .network }
        try await scroll(by: 5000)
        try await wait("the next page does not fail") { list.catalog.nextFailure == .network }
        try await rest()
        #expect(list.catalog.rows?.count == 30)

        service.change { $0.failure = nil }
        workspace.serverMayBeInReach()
        try await wait("the next page does not come") { (list.catalog.rows?.count ?? 0) > 30 }
        #expect(list.catalog.nextFailure == nil)
    }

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

    /// The limit of the cache says nothing about pictures that a view holds, so the test looks at the pictures.
    @Test
    func aLongListKeepsFewPictures() async throws {
        defer { close() }
        UserDefaults.standard.set(ListShape.tiles.rawValue, forKey: ListShape.key)
        let items = samples(600, hasCovers: true)
        try storeCovers(of: items, .tile)
        let list = list(items)
        try await show(list)

        let files = items.compactMap { $0.cover?.fileID }
        var pictures: [String: Weak] = [:]
        for _ in 0..<20 {
            try await scroll(by: 1000, step: 60)
            for file in files {
                if let picture = cache.cached(file, .tile) { pictures[file] = Weak(picture) }
            }
        }
        try await rest()
        #expect(pictures.count > 200)
        let bytes = pictures.values.reduce(0) { $0 + ($1.picture.map { $0.bytesPerRow * $0.height } ?? 0) }
        #expect(bytes <= 48 << 20)

        // The cache is empty then, and only the views hold pictures.
        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        try await wait("the views keep pictures that are out of sight") {
            pictures.values.count { $0.picture != nil } < 60
        }
    }

    private final class Weak {
        weak var picture: CGImage?

        init(_ picture: CGImage) { self.picture = picture }
    }
}
