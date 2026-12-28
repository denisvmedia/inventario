import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

@MainActor
struct FileTileTests {
    @Test
    func aLargerFontLetsTheFileNameWrap() throws {
        func height(_ title: String, _ size: DynamicTypeSize) throws -> CGFloat {
            let file = try InventarioCore.Attachment.sample("book", title: title)
            let tile = NamedFilePicture(file: file).environment(\.dynamicTypeSize, size)
            return UIHostingController(rootView: tile).sizeThatFits(in: CGSize(width: 128, height: 3000)).height
        }
        let short = "Book"
        let long = "Service book of the bicycle, all pages in one file.pdf"
        let compact = try height(short, .large)
        let regular = try height(long, .large)
        #expect(regular == compact)
        for size in DynamicTypeSize.allCases where size > .large {
            let single = try height(short, size)
            let wrapped = try height(long, size)
            #expect(wrapped > single, "File title at \(size)")
        }
    }
}

/// What the tab Files does with the lists of the system, and the head around them. They work only in a window.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(5)))
struct FilesPageTests {
    private let device = Device()
    private let service = StubFileServer()

    @MainActor
    private struct Bench {
        let list: FileList
        let hosted: HostedWindow

        /// The list that is on the screen now.
        var scroll: UIScrollView {
            get throws {
                func search(_ view: UIView) -> UIScrollView? {
                    if let view = view as? UIScrollView, view.contentSize.height > view.bounds.height { return view }
                    return view.subviews.lazy.compactMap(search).first
                }
                return try #require(search(hosted.window))
            }
        }

        /// The search field moves up with the files, until it is in the row of the buttons.
        var head: CGFloat {
            get throws {
                let field = try #require(hosted.fields.first)
                return field.convert(field.bounds, to: nil).minY
            }
        }
    }

    /// Shows the page as on an iPhone, and waits until the files are in sight.
    private func show(
        _ shape: ListShape, canWrite: Bool = true, width: CGFloat = 390, language: String = "en"
    ) async throws -> Bench {
        UserDefaults.standard.set(shape.rawValue, forKey: ListShape.keyOfFiles)
        let files = try (0..<60).map { try InventarioCore.Attachment.sample("file-\($0)", title: "File \($0)") }
        service.change { $0.files = files }
        let workspace = try await Workspace.sample(role: canWrite ? .owner : .viewer)
        let home = try await device.home(StubInventories(.sample("home")))
        let list = FileList(in: workspace.inventory, service: service)
        let hosted = try HostedWindow(
            NavigationStack { FileListPage(list: list, workspace: workspace) }
                .environment(home)
                .environment(\.frameLayout, FrameLayout(size: CGSize(width: width, height: 800)))
                .environment(\.locale, Locale(identifier: language))
        )
        hosted.window.frame = CGRect(x: 0, y: 0, width: width, height: 800)
        try await see("There are no files") { !list.place.sight.items.isEmpty }
        try await rest()
        return Bench(list: list, hosted: hosted)
    }

    /// The list, also when all of its files fit into the window. The chips scroll, too, but not up and down.
    private func scrollView(in view: UIView) -> UIScrollView? {
        if let view = view as? UIScrollView, view.bounds.height > 300 { return view }
        return view.subviews.lazy.compactMap(scrollView).first
    }

    private func close(_ bench: Bench) {
        bench.hosted.close()
        bench.hosted.window.rootViewController = nil
        UserDefaults.standard.removeObject(forKey: ListShape.keyOfFiles)
    }

    private func see(_ comment: Comment, until isMet: () -> Bool) async throws {
        for _ in 0..<150 where !isMet() { try await Task.sleep(for: .milliseconds(100)) }
        try #require(isMet(), comment)
    }

    private func rest() async throws { try await Task.sleep(for: .milliseconds(600)) }

    // MARK: - The selection

    /// Two fingers on the rows begin a selection. The system asks the list whether they may, and then tells about the
    /// first row.
    @Test(arguments: [true, false])
    func theSystemSelectsRows(canWrite: Bool) async throws {
        let bench = try await show(.list, canWrite: canWrite)
        defer { close(bench) }
        let rows = try #require(try bench.scroll as? UICollectionView)
        let delegate = try #require(rows.delegate)
        let row = IndexPath(item: 1, section: 1)
        let begins = delegate.collectionView?(rows, shouldBeginMultipleSelectionInteractionAt: row) ?? false
        #expect(begins == canWrite)
        // The list of an iPad ignores the calls that follow.
        guard begins, UIDevice.current.userInterfaceIdiom == .phone else { return }

        try await see("The row is not selected") {
            // On a busy computer the list can miss the first call.
            if bench.list.selection.ids.isEmpty {
                rows.selectItem(at: row, animated: false, scrollPosition: [])
                delegate.collectionView?(rows, didSelectItemAt: row)
            }
            return bench.list.selection.ids == ["file-1"]
        }
        #expect(bench.list.selection.isActive)
    }

    /// The person presses a file in the middle of the list, and it has to stay under the finger.
    @Test(arguments: [ListShape.list, .tiles])
    func theFilesStayWhereTheyAre(shape: ListShape) async throws {
        let bench = try await show(shape)
        defer { close(bench) }
        try bench.scroll.contentOffset.y += 500
        try await rest()
        let place = try bench.scroll.contentOffset.y
        bench.list.selection.begin(with: "file-20")
        try await rest()
        #expect(abs(try bench.scroll.contentOffset.y - place) < 1)
        bench.list.selection.end()
        try await rest()
        #expect(abs(try bench.scroll.contentOffset.y - place) < 1)
    }

    /// The system moves buttons of a bar into a menu when their texts are too long, and Trash was one of them.
    @Test(arguments: ["en", "cs", "ru"])
    func theBarShowsAllItsButtons(language: String) async throws {
        let bench = try await show(.tiles, width: 375, language: language)
        defer { close(bench) }
        bench.list.selection.begin(with: "file-1")
        // The button with a text, between the two with a symbol.
        func hasMiddle(_ view: UIView) -> Bool {
            let frame = view.convert(view.bounds, to: nil)
            let isMiddle = frame.minY > 650 && 40...60 ~= frame.height && 90...230 ~= frame.width
            return isMiddle && abs(frame.midX - 187.5) < 10 || view.subviews.contains(where: hasMiddle)
        }
        try await see("The bar has a menu in the place of buttons") { hasMiddle(bench.hosted.window) }
    }

    // MARK: - The head

    /// A filter goes away, and the list gets another form a moment later, as in the sheet with both.
    @Test
    func theHeadComesBackAfterAFilter() async throws {
        let bench = try await show(.tiles)
        defer { close(bench) }
        let start = try bench.head
        bench.list.change { $0.kind = .documents }
        try await rest()
        bench.list.change { $0.kind = nil }
        try await rest()
        UserDefaults.standard.set(ListShape.list.rawValue, forKey: ListShape.keyOfFiles)
        try await see("The form stays") { bench.list.place.sight.form?.kind == .rows }
        try await rest()
        #expect(abs(try bench.head - start) < 1)
    }

    /// The new list can begin at its top although the old one was a little further down, and in the middle it goes on
    /// where the old one was.
    @Test(arguments: [(60, true), (900, false)])
    func theHeadFollowsAnotherForm(distance: CGFloat, isAtTop: Bool) async throws {
        let bench = try await show(.tiles)
        defer { close(bench) }
        let start = try bench.head
        try bench.scroll.contentOffset.y += distance
        try await rest()
        #expect(try bench.head < start - 30)

        for shape in [ListShape.list, .tiles] {
            UserDefaults.standard.set(shape.rawValue, forKey: ListShape.keyOfFiles)
            try await see("The form stays") { bench.list.place.sight.form?.kind == (shape == .list ? .rows : .tiles) }
            try await rest()
            let distance = abs(try bench.head - start)
            #expect(isAtTop ? distance < 1 : distance > 30, "\(shape)")
            #expect(try bench.scroll.contentOffset.x == 0)
        }
    }

    /// The chips are above the files and move with them, so they are in sight only at the very top.
    @Test(arguments: [(ListShape.tiles, 390), (.list, 390), (.tiles, 834), (.list, 834)])
    func aSearchBeginsAtTheTop(shape: ListShape, width: CGFloat) async throws {
        let bench = try await show(shape, width: width)
        defer { close(bench) }
        for (search, count) in [("lamp", 3), ("", 40), ("chair", 30)] {
            let files = try (0..<count).map {
                try InventarioCore.Attachment.sample("\(search)-\($0)", title: "\(search) \($0)")
            }
            service.change { $0.files = files }
            bench.list.change { $0.search = search }
            try await see("The files stay") { bench.list.rows?.first?.id == files[0].id }
            try await rest()
            let list = try #require(scrollView(in: bench.hosted.window))
            #expect(abs(list.contentOffset.y + list.adjustedContentInset.top) < 1, "\(search)")
        }
    }

    /// Each filter leads to the top of the list. The second one in a row changes nothing above the files, and then
    /// SwiftUI also moves them to the side.
    @Test
    func aFilterMovesNothingToTheSide() async throws {
        let bench = try await show(.tiles)
        defer { close(bench) }
        for kind in FileKind.allCases {
            let files = try (0..<40).map {
                try InventarioCore.Attachment.sample("\(kind)-\($0)", title: "Other \($0)")
            }
            service.change { $0.files = files }
            bench.list.change { $0.kind = kind }
            try await see("The files stay") { bench.list.rows?.first?.id == files[0].id }
            try await rest()
            #expect(try bench.scroll.contentOffset.x == 0, "\(kind)")
        }
    }
}
