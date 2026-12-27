import Foundation
import Synchronization

@testable import InventarioApp
@testable import InventarioCore

/// A server for forms without a network.
nonisolated final class StubForm: ItemFormService {
    struct Answers {
        var form: Result<ItemForm, Failure> = .failure(.missing)
        var draftFiles: [Attachment] = []
        var types: Result<[ItemType], Failure> = .success([])
        /// How long the types take.
        var delay = Duration.zero
        /// Runs for each save, and can keep the form as a step of a real one does.
        var save: @Sendable (ItemForm, FormErrand) async throws -> Item.ID = { _, _ in "item-1" }
        /// What is on the photos.
        var products: @Sendable (ItemForm) async throws -> [ScannedProduct] = { _ in throw Failure.scanUnavailable }
        var review: Result<String, Failure> = .success("review")
        /// The forms whose photos somebody wanted to recognize.
        var recognized: [ItemForm] = []
        /// The forms that somebody wanted to save.
        var saved: [ItemForm] = []
        var drafts: [ItemForm] = []
    }

    private let answers = Mutex(Answers())

    var now: Answers { answers.withLock { $0 } }
    func change(_ body: (inout Answers) -> Void) { answers.withLock { body(&$0) } }

    func form(for subject: ItemForm.Subject, in inventory: Inventory) async throws -> ItemForm { try now.form.get() }
    func files(ofDraft id: ItemDraft.ID, in inventory: Inventory) async throws -> [Attachment] { now.draftFiles }
    func itemTypes(of inventory: Inventory) async throws -> [ItemType] {
        try await Task.sleep(for: now.delay)
        return try now.types.get()
    }

    func save(_ form: ItemForm, _ errand: FormErrand) async throws -> Item.ID {
        let save = answers.withLock { answers in
            answers.saved.append(form)
            return answers.save
        }
        return try await save(form, errand)
    }

    func saveDraft(_ form: ItemForm, _ errand: FormErrand) async throws {
        answers.withLock { $0.drafts.append(form) }
    }

    func addSeller(_ values: [String: String], in inventory: Inventory) async throws -> Seller {
        Seller(id: "s1", name: values["name"] ?? "", website: "", contact: "", note: "", itemCount: 0)
    }

    func item(_ id: Item.ID, in inventory: Inventory) async throws -> Item { throw Failure.missing }

    func recognize(_ form: ItemForm, _ errand: FormErrand) async throws -> [ScannedProduct] {
        let products = answers.withLock { answers in
            answers.recognized.append(form)
            return answers.products
        }
        return try await products(form)
    }

    func startReview(of form: ItemForm, _ errand: FormErrand) async throws -> String { try now.review.get() }
}

extension ItemType {
    static let samples = [
        ItemType(id: "t1", slug: "tools", name: "Tools", icon: "hammer"),
        ItemType(id: "t2", slug: "furniture", name: "Furniture", icon: "armchair"),
        ItemType(id: "t3", slug: "other", name: "Other", icon: "package")
    ]
}

/// A device with an open inventory, whose forms a test opens again and again.
@MainActor
struct FormDevice {
    let service = StubForm()
    let inventories: StubInventories
    let workspace: Workspace
    let store: FormStore
    let captures: CaptureStore

    init(
        _ inventories: StubInventories = StubInventories(), types: [ItemType] = ItemType.samples
    ) async throws {
        self.inventories = inventories
        inventories.change { $0.itemTypes = .success(types) }
        workspace = try await .sample(inventories)
        await workspace.loadLists()
        let folder = URL.temporaryDirectory.appending(path: "form-tests-\(UUID().uuidString)")
        store = FormStore(borrowedIn: folder)
        captures = CaptureStore(borrowedIn: folder.appending(path: "captures"))
    }

    /// The page of a form, as it is made when the form opens or comes back.
    func open(_ subject: ItemForm.Subject, start: NewItem? = nil) -> FormModel {
        FormModel(subject, start: start, in: workspace, service: service, store: store, captures: captures)
    }

    static func item(_ record: JSONObject) throws -> ItemForm {
        try ItemForm(item: ["data": ["id": "1", "attributes": .object(record)]], currency: "EUR")
    }
}
