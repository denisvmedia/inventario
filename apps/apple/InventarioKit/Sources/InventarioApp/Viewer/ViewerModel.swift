import InventarioCore
import Observation
import SwiftUI

/// What the viewer changes on the server.
protocol ViewerWriting: Sendable {
    func setCover(_ photo: Attachment.ID, of item: Item.ID, in inventory: Inventory) async throws
    func unlink(_ file: Attachment, from item: Item.ID, in inventory: Inventory) async throws
}

extension Connection: ViewerWriting {}

/// The files of the viewer, which one is in sight, and what a person can do with it.
@Observable
final class ViewerModel {
    /// An entry of the menu, in the order of the menu.
    enum Entry: Equatable {
        case open(Attachment.Link)
        case save, openElsewhere, setCover, unlink
    }

    /// A copy of a file on its way out of the app.
    enum HandOff: Equatable {
        /// Another app gets it from the share sheet.
        case share(URL)
        /// The person chooses a place for it.
        case save(URL)
    }

    let files: [Attachment]
    /// The item whose page has opened the viewer.
    let item: Item.ID?
    /// The page in the middle of the window.
    private(set) var current: Int
    private(set) var controls = ViewerControls()
    /// What the system covers of the window.
    var safeArea = EdgeInsets()
    /// Whether a finger takes the photo away at the moment.
    private(set) var isDragged = false
    private(set) var handOff: HandOff?
    /// Whether the person has to agree to the removal of the file.
    var asksForRemoval = false
    /// Whether a file gets ready for another app. It is one at a time, and it can take a while for a film.
    var isPreparing: Bool { preparation != nil }
    /// The new cover, and the removal of an attachment.
    let change = Submission()

    private var preparation: Task<Void, Never>?
    @ObservationIgnored private var pages: [Int: FilePage] = [:]
    @ObservationIgnored private let workspace: Workspace
    @ObservationIgnored private let banners: Banners?
    @ObservationIgnored private let store: any ViewerFiles
    @ObservationIgnored private let service: any ViewerWriting

    init(
        _ files: [Attachment], start: Int, item: Item.ID?, in workspace: Workspace, banners: Banners?,
        store: any ViewerFiles, service: any ViewerWriting
    ) {
        self.files = files
        self.item = item
        self.workspace = workspace
        self.banners = banners
        self.store = store
        self.service = service
        current = min(max(start, 0), max(files.count - 1, 0))
        guard !files.isEmpty else { return }
        turn(to: current)
        rest(at: current)
    }

    /// Nil when the app has come back without the files.
    var file: Attachment? { files.indices.contains(current) ? files[current] : nil }

    /// Only a photo can be without its bars. They are back for a file on its way out, because the share sheet points at
    /// its button.
    var hasControls: Bool { !isDragged && (controls.areShown || file?.isPhoto != true || handOff != nil) }

    /// The small pictures of the files, when there are several photos to choose from.
    ///
    /// A preview of the system has them, too. It lives in another process and takes every swipe, so they are the way to
    /// the next file.
    var hasStrip: Bool {
        switch pages[current]?.kind {
        case .photo: files.count(where: \.isPhoto) > 1
        case .preview: files.count > 1
        default: false
        }
    }

    /// What the system and the bars cover of the window.
    var covered: EdgeInsets {
        var covered = safeArea
        covered.top += ViewerBars.height
        if hasStrip { covered.bottom += ViewerStrip.height }
        return covered
    }

    private var sources: ViewerSources { workspace.items.sources }

    /// Where the photo in sight belongs on the page below.
    func home(in window: CGRect) -> ViewerSources.Place? { sources.home(in: window) }

    // MARK: - Pages

    func page(_ index: Int) -> FilePage {
        if let page = pages[index] { return page }
        let page = FilePage(files[index], from: store, missed: workspace.missed)
        pages[index] = page
        return page
    }

    /// Another page is in the middle of the window.
    func turn(to index: Int) {
        current = index
        for (other, page) in pages where abs(other - index) > 1 {
            page.close()
            pages[other] = nil
        }
        for near in index - 1...index + 1 where files.indices.contains(near) { page(near).approach() }
        remember()
    }

    /// The page has come to rest.
    func rest(at index: Int) {
        controls.turn()
        for (other, page) in pages where other != index { page.leave() }
        page(index).open()
    }

    /// The person chooses a file from the strip.
    func choose(_ index: Int) {
        guard index != current else { return }
        turn(to: index)
        rest(at: index)
    }

    /// The system needs memory. The page in sight keeps what it shows.
    func saveMemory() {
        for (index, page) in pages where index != current { page.forget() }
    }

    /// The viewer is gone.
    func end() {
        pages.values.forEach { $0.close() }
        pages = [:]
        preparation?.cancel()
        discardCopy()
        (sources.current, sources.empty) = (nil, nil)
        Task { [store] in await store.trim() }
    }

    func retry() { page(current).retry() }

    /// The page below follows the viewer: its strip has the photo in sight, and the viewer goes back into it.
    private func remember() {
        guard let file else { return }
        if let item, file.isPicture { workspace.items.photos[item] = file.id }
        let source = sources.current?.moved(to: file)
        if sources.current != source { sources.current = source }
    }

    // MARK: - Fingers

    func tap() { controls.tap() }

    func enlarge(_ isEnlarged: Bool) {
        if isEnlarged != controls.isEnlarged { controls.enlarge(isEnlarged) }
    }

    /// The place of the photo on the page below is empty while a finger has the photo.
    func drag(_ isDragged: Bool) {
        self.isDragged = isDragged
        sources.empty = isDragged ? sources.current : nil
    }

    // MARK: - The menu

    /// The file is the cover of its item already.
    private var isCover: Bool { item.map { workspace.items.covers[$0] == file?.id } ?? false }

    var menu: [Entry] {
        guard let file else { return [] }
        var entries: [Entry] = item == nil ? file.owners.map(Entry.open) : []
        entries += [.save, .openElsewhere]
        guard let item, workspace.canWrite else { return entries }
        if file.canBeCover(of: item), !isCover { entries.append(.setCover) }
        if !file.links(to: item).isEmpty { entries.append(.unlink) }
        return entries
    }

    func setCover() {
        guard let item, let file else { return }
        change.run { [service, workspace] in
            try await service.setCover(file.id, of: item, in: workspace.inventory)
        } onSuccess: { [workspace, banners] in
            workspace.items.covers[item] = file.id
            banners?.show(.Viewer.coverSet)
            workspace.reload()
        } onFailure: { [banners] in
            banners?.show($0.text)
        }
    }

    /// `onDone` leaves the viewer.
    func unlink(onDone: @escaping () -> Void) {
        guard let item, let file else { return }
        change.run { [service, workspace] in
            try await service.unlink(file, from: item, in: workspace.inventory)
        } onSuccess: { [workspace] in
            onDone()
            workspace.reload()
        } onFailure: { [banners] in
            banners?.show($0.text)
        }
    }

    // MARK: - Handing a file out

    func share() { hand(HandOff.share) }
    func save() { hand(HandOff.save) }

    private func hand(_ way: @escaping (URL) -> HandOff) {
        guard let file, handOff == nil, preparation == nil else { return }
        preparation = Task { [weak self, store, banners] in
            let result: Result<URL, any Error>
            do { result = .success(try await store.copy(of: file)) } catch { result = .failure(error) }
            guard !Task.isCancelled, let self else {
                if case .success(let copy) = result { store.discard(copy) }
                return
            }
            preparation = nil
            switch result {
            case .success(let copy): handOff = way(copy)
            case .failure(let error): banners?.show((error as? Failure ?? .unexpected).text)
            }
        }
    }

    var fileToSave: URL? {
        if case .save(let copy) = handOff { copy } else { nil }
    }

    /// The other app has what it needs, or the person has changed their mind.
    func shared() { discardCopy() }

    func saved(_ result: Result<URL, any Error>) {
        if case .success = result {
            banners?.show(.Viewer.fileSaved)
        } else {
            banners?.show(Failure.storage.text)
        }
        discardCopy()
    }

    private func discardCopy() {
        switch handOff {
        case .share(let copy), .save(let copy): store.discard(copy)
        case nil: break
        }
        handOff = nil
    }
}

extension Attachment {
    /// The items and places that it is attached to.
    var owners: [Link] { links.filter { $0.route != nil && !$0.entityName.isBlank } }
}

extension Attachment.Link {
    /// The page of what the file is attached to. Nil for a backup and for a kind that this version does not know.
    var route: Route? {
        switch entityType {
        case "commodity": .item(id: entityId)
        case "area": .place(.area, id: entityId)
        case "location": .place(.location, id: entityId)
        default: nil
        }
    }

    var symbol: String {
        switch entityType {
        case "area": "square.split.bottomrightquarter"
        case "location": "house"
        default: "shippingbox"
        }
    }
}
