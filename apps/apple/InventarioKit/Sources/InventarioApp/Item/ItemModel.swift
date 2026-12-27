import InventarioCore
import Observation

/// What the page of an item asks the server for.
protocol ItemPageService: Sendable {
    func item(_ id: Item.ID, in inventory: Inventory) async throws -> Item
    func files(ofItem id: Item.ID, in inventory: Inventory, page: Int) async throws -> Page<Attachment>
    func documents(ofItem id: Item.ID, in inventory: Inventory) async throws -> [LinkedDocument]
    func care(ofItem id: Item.ID, in inventory: Inventory) async throws -> [CareRecord]
}

extension Connection: ItemPageService {}

/// The page of an item: what the list knew of it, and the parts that come from the server. Each part loads and fails
/// on its own, and keeps what it had when a reload fails.
@Observable
final class ItemModel {
    let id: Item.ID
    /// What a list shows of the item. It is there first.
    private(set) var summary: ListedItem?
    private(set) var item: Item?
    private(set) var failure: Failure?
    /// Whether the server has said that there is no such item any more.
    private(set) var isGone = false
    /// Nil before the first answer.
    private(set) var files: [Attachment]?
    private(set) var filesFailure: Failure?
    /// Nil before the first answer, and on a server that knows no such links.
    private(set) var documents: [LinkedDocument]?
    private(set) var documentsFailure: Failure?
    /// Its loans, service records, reminders and so on. Nil before the first answer.
    private(set) var care: [CareRecord]?
    private(set) var careFailure: Failure?

    /// The version of the workspace that the last load was for, once it has ended.
    @ObservationIgnored private var settled = -1
    @ObservationIgnored private let inventory: Inventory
    @ObservationIgnored private let service: any ItemPageService
    /// Gets the failure of each part, because the page loads again when the server is back in reach.
    @ObservationIgnored private let missed: (Failure) -> Void

    /// How many pages of files are loaded at most.
    static let mostPages = 10

    /// `opened` is the row that a list has opened last, of this item or of another one.
    init(
        _ id: Item.ID, opened: ListedItem?, in inventory: Inventory, service: any ItemPageService,
        missed: @escaping (Failure) -> Void
    ) {
        self.id = id
        self.inventory = inventory
        self.service = service
        self.missed = missed
        if let opened, opened.id == id { summary = opened }
    }

    /// Why parts of the page are missing. The page says it once when nothing could be loaded.
    var partFailures: (files: Failure?, documents: Failure?) {
        failure == nil ? (filesFailure, documentsFailure) : (nil, nil)
    }

    /// The photos in the order of the strip.
    var photos: [ItemPhoto] { ItemPhoto.all(summary?.cover, in: files) }

    /// The same for the loans, service records, reminders and so on.
    var careFailureToShow: Failure? { failure == nil ? careFailure : nil }

    /// Whether the files can still come with this load.
    var isWaitingForFiles: Bool { files == nil && filesFailure == nil }
    var isWaitingForCare: Bool { care == nil && careFailure == nil }

    /// The records that have not ended. The others are in the history.
    var openCare: [CareRecord] { (care ?? []).filter(\.isOpen) }

    /// Loads the page for a version of the workspace, unless it is here already: a page that another one has covered
    /// comes back as it was.
    func load(_ version: Int) async {
        let failures = [failure, filesFailure, documentsFailure, careFailure]
        guard version != settled || failures.contains(where: { $0 != nil }) else { return }
        settled = -1
        async let item: Void = loadItem()
        async let files: Void = loadFiles()
        async let documents: Void = loadDocuments()
        async let care: Void = loadCare()
        _ = await (item, files, documents, care)
        if !Task.isCancelled { settled = version }
    }

    /// Waits until the page is that of this version, so that the sign of a pull goes away with the old one.
    func finish(_ version: Int) async {
        while settled < version {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
        }
    }

    private func loadItem() async {
        failure = nil
        do {
            let item = try await service.item(id, in: inventory)
            guard !Task.isCancelled else { return }
            show(item)
        } catch {
            guard let failure = note(error) else { return }
            isGone = failure == .missing
            self.failure = failure
        }
    }

    private func show(_ item: Item) {
        self.item = item
        summary = item.summary
        isGone = false
    }

    private func loadFiles() async {
        filesFailure = nil
        let isFirst = files == nil
        do {
            var found: [Attachment] = []
            var number = 0
            var page: Page<Attachment>
            repeat {
                number += 1
                page = try await service.files(ofItem: id, in: inventory, page: number)
                guard !Task.isCancelled else { return }
                // A file can move to another page between two requests, and then it comes twice.
                found += page.entries.filter { file in !found.contains { $0.id == file.id } }
                if isFirst || !page.hasMore || number == Self.mostPages { files = found }
            } while page.hasMore && number < Self.mostPages
        } catch {
            filesFailure = note(error)
        }
    }

    private func loadDocuments() async {
        documentsFailure = nil
        do {
            let documents = try await service.documents(ofItem: id, in: inventory)
            if !Task.isCancelled { self.documents = documents }
        } catch Failure.missing {
            documents = nil
        } catch {
            documentsFailure = note(error)
        }
    }

    private func loadCare() async {
        careFailure = nil
        do {
            let care = try await service.care(ofItem: id, in: inventory)
            if !Task.isCancelled { self.care = care }
        } catch {
            careFailure = note(error)
        }
    }

    /// Nil for a request that was canceled.
    private func note(_ error: any Error) -> Failure? {
        guard !Task.isCancelled, let failure = error as? Failure else { return nil }
        missed(failure)
        return failure
    }
}
