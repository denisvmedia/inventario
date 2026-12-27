import Foundation
import Synchronization

@testable import InventarioCore

/// A form on a device, and the server that it talks to.
final class FormBench: Sendable {
    let folder: Folder
    let world = StubForms()
    let server: StubServer
    let connection: Connection
    let inventory = Inventory.sample("home")
    let context: FormContext

    static let owner = DataOwner(scope: "scope", account: "user")

    init(fields: [CustomField] = []) async throws {
        folder = try Folder()
        server = try await StubServer { [world] in world.answer($0) ?? .status(418) }
        connection = try Connection.sample(server)
        context = FormContext(
            currency: "EUR",
            types: [
                ItemType(id: "t1", slug: "tools", name: "Tools", icon: ""),
                ItemType(id: "t2", slug: "other", name: "Other", icon: "")
            ],
            fields: fields
        )
    }

    /// The forms of an app that starts now.
    var store: FormStore { FormStore(folder.accounts, of: Self.owner) }

    /// The last parts of the requests since the one with the number `first`, such as `POST drafts`.
    func requests(from first: Int = 0) -> [String] {
        server.requests.dropFirst(first).map { request in
            "\(request.method) " + (request.target.prefix { $0 != "?" }.split(separator: "/").last ?? "")
        }
    }

    /// What the server has as an item.
    func item(_ id: String) throws -> JSONObject {
        try JSONValue(json: Data((world.item(id) ?? "{}").utf8)).object
    }
}

/// A person at a form. Each step is on the disk, and `restart` begins again with what is there.
final class FormUser: Sendable {
    let bench: FormBench
    let copy: FormCopy
    private let current: Mutex<ItemForm>
    /// Ends the app at a step: it counts the times that the form was kept, and from this one on nothing goes on.
    private let end = Mutex<(count: Int, at: Int?)>((0, nil))

    /// `device` is another one than that of the bench.
    init(_ bench: FormBench, _ form: ItemForm, on device: Folder? = nil) {
        self.bench = bench
        current = Mutex(form)
        let store = device.map { FormStore($0.accounts, of: FormBench.owner) } ?? bench.store
        copy = store.copy(of: form.subject, in: bench.inventory.id)
    }

    /// A new item with a name.
    static func new(at bench: FormBench, name: String = "Drill") async throws -> FormUser {
        var form = ItemForm(new: UUID(), currency: "EUR")
        form.fill(in: bench.context)
        form.values.name = name
        return FormUser(bench, form)
    }

    static func item(_ id: String, at bench: FormBench) async throws -> FormUser {
        FormUser(bench, try await bench.connection.form(for: .item(id), in: bench.inventory))
    }

    static func draft(_ id: String, at bench: FormBench, on device: Folder? = nil) async throws -> FormUser {
        FormUser(bench, try await bench.connection.form(for: .draft(id), in: bench.inventory), on: device)
    }

    var form: ItemForm {
        get { current.withLock { $0 } }
        set { current.withLock { $0 = newValue } }
    }

    /// Changes values as a person does.
    func type(_ change: (inout FormValues) -> Void) {
        copy.keep(current.withLock { form in
            change(&form.values)
            return form
        }, FormView())
    }

    func add(_ content: String, name: String = "Drill.jpg", type: String = "image/jpeg") throws {
        try add(Data(content.utf8), name: name, type: type)
    }

    func add(_ content: Data, name: String, type: String) throws {
        let id = UUID()
        let url = try copy.newFile(id)
        try content.write(to: url)
        let staged = StagedFile(url, title: name, mimeType: type, isDocument: !type.hasPrefix("image/"))
        current.withLock { $0.files.append(FormFile(id: id, staged)) }
    }

    /// The app ends when the form is kept for the time with this number.
    func ends(at step: Int) { end.withLock { $0 = (0, step) } }

    @discardableResult
    func save() async throws -> Item.ID { try await bench.connection.save(form, errand) }
    func saveDraft() async throws { try await bench.connection.saveDraft(form, errand) }
    func recognize() async throws -> [ScannedProduct] { try await bench.connection.recognize(form, errand) }
    func startReview() async throws -> String { try await bench.connection.startReview(of: form, errand) }

    /// The app starts again with what is on the disk.
    func restarted() throws -> FormUser {
        guard let stored = bench.store.copy(of: form.subject, in: bench.inventory.id).read() else {
            throw Failure.storage
        }
        return FormUser(bench, stored.form)
    }

    private var errand: FormErrand {
        FormErrand(
            inventory: bench.inventory, owner: FormBench.owner, context: bench.context,
            copy: { [copy] in copy.file($0) },
            keep: { [self] form in
                let isOver = end.withLock { end in
                    end.count += 1
                    return end.at.map { end.count > $0 } ?? false
                }
                if isOver { throw CancellationError() }
                current.withLock { $0 = form }
                try await copy.store(form, FormView())
                // It is on the disk, and then the app ends.
                if end.withLock({ $0.count == $0.at }) { throw CancellationError() }
            }
        )
    }
}
