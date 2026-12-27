import CoreGraphics
import Foundation
import Synchronization

/// A form as the device keeps it.
public struct StoredForm: Sendable, Equatable, Codable {
    /// What it was opened for. A form for a draft can go on as the one of an item.
    let subject: ItemForm.Subject
    let inventory: Inventory.ID
    var opened: Date
    /// How often it has come back by itself since it was in sight for a while.
    var returns = 0
    public var form: ItemForm
    public var view: FormView
}

/// The open forms of an account on the device. Each has a folder with its values and the files that a person has added.
/// It stays there until the person has saved or discarded the form.
///
/// So a form is not lost when the app ends at any moment, when the session ends, or when another inventory opens: it
/// comes back with its inventory.
public struct FormStore: Sendable {
    /// A form that ends the app each time comes back only this often by itself.
    private static let mostReturns = 3

    private let root: @Sendable () throws -> URL

    public init(_ folders: AccountFolders, of owner: DataOwner) {
        root = { try folders.folder("forms", of: owner, in: .lasting) }
    }

    /// For an operator who acts as somebody else: nothing of it is there after the next start.
    public init(borrowedIn folder: URL = TemporaryFile.picked.url()) {
        root = {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }
    }

    /// The form that was opened last in an inventory and is still open.
    public func reopened(in inventory: Inventory.ID) -> ItemForm.Subject? {
        FormCopy.queue.sync { reopen(in: inventory) }
    }

    private func reopen(in inventory: Inventory.ID) -> ItemForm.Subject? {
        let folders = (try? root()).flatMap {
            try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)
        } ?? []
        let found = folders.compactMap { folder in FormCopy.read(in: folder).map { (folder, $0) } }
            .filter { $1.inventory == inventory && $1.returns < Self.mostReturns }
            .max { $0.1.opened < $1.1.opened }
        guard let (folder, form) = found else { return nil }
        var next = form
        next.returns += 1
        try? FormCopy.write(next, in: folder)
        return form.subject
    }

    /// The copy of a form, which is empty for one that was not open before.
    public func copy(of subject: ItemForm.Subject, in inventory: Inventory.ID) -> FormCopy {
        FormCopy(subject, in: inventory) { [root] in
            // The id of an item comes from a server.
            try root().appending(path: AccountFolders.folderName(subject.name), directoryHint: .isDirectory)
        }
    }
}

extension ItemForm.Subject {
    /// Tells the files of one form from those of another.
    var name: String {
        switch self {
        case .new(let id): "new \(id)"
        case .item(let id): "item \(id)"
        case .draft(let id): "draft \(id)"
        }
    }
}

/// The copy of one form. The one that was made last for a form is the only one that can still write.
public final class FormCopy: Sendable {
    private struct State {
        /// What is to be written next.
        var next: StoredForm?
        var isGone = false
        /// How often the form has come back. Every write has the number, until the form is in sight for a while.
        var returns = 0
    }

    /// Which copy may write in each folder.
    private static let owners = Mutex<[URL: ObjectIdentifier]>([:])
    /// Every write is on this queue, so that an older one never comes last.
    fileprivate static let queue = DispatchQueue(label: "forms")
    private static let file = "form.json"

    private let subject: ItemForm.Subject
    private let inventory: Inventory.ID
    private let opened = Date()
    private let place: @Sendable () throws -> URL
    private let state = Mutex(State())

    fileprivate init(
        _ subject: ItemForm.Subject, in inventory: Inventory.ID, at place: @escaping @Sendable () throws -> URL
    ) {
        self.subject = subject
        self.inventory = inventory
        self.place = place
        // What the copy before this one still has to write comes first.
        Self.queue.sync {
            if let folder = try? place() { Self.owners.withLock { $0[folder] = ObjectIdentifier(self) } }
        }
    }

    /// What was in the form when the app or its page went away.
    public func read() -> StoredForm? {
        let form = Self.queue.sync { (try? place()).flatMap(Self.read) }
        state.withLock { $0.returns = form?.returns ?? 0 }
        return form
    }

    /// The form is in sight, and the app has not ended. The next write says so.
    public func hasStayed() { state.withLock { $0.returns = 0 } }

    /// Keeps the form as soon as there is time for it. A form that is newer takes the place of one that waits.
    public func keep(_ form: ItemForm, _ view: FormView) {
        let isFirst = state.withLock { state in
            defer { state.next = stored(form, view, returns: state.returns) }
            return state.next == nil
        }
        guard isFirst else { return }
        Self.queue.async { [self] in
            let next = state.withLock { state in
                defer { state.next = nil }
                return state.next
            }
            if let next { try? write(next) }
        }
    }

    /// Keeps the form before a step that must not be forgotten.
    @concurrent
    public func store(_ form: ItemForm, _ view: FormView) async throws {
        try Self.queue.sync {
            let returns = state.withLock { state in
                state.next = nil
                return state.returns
            }
            try write(stored(form, view, returns: returns))
        }
    }

    /// Deletes the form with its files.
    public func remove() {
        state.withLock { ($0.next, $0.isGone) = (nil, true) }
        Self.queue.sync {
            guard let folder = try? place(), owns(folder) else { return }
            try? FileManager.default.removeItem(at: folder)
        }
    }

    // MARK: - The files

    /// Where the copy of a new file goes.
    public func newFile(_ id: FormFile.ID) throws -> URL {
        do {
            let folder = try place()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder.appending(path: id.uuidString)
        } catch {
            throw Failure.storage
        }
    }

    /// Where the copy of a file is.
    public func file(_ id: FormFile.ID) -> URL {
        (try? place().appending(path: id.uuidString)) ?? TemporaryFile.picked.url()
    }

    public func remove(_ file: FormFile) {
        if file.attachment == nil { try? FileManager.default.removeItem(at: self.file(file.id)) }
    }

    /// The picture of a file, with at most `longerSide` pixels on its longer side. Nil for a file that is none.
    @concurrent
    public func picture(of file: FormFile, longerSide: Int) async -> CGImage? {
        file.isPhoto ? PictureFile.decode(self.file(file.id), longerSide: longerSide) : nil
    }

    /// Deletes what the form does not know: copies that were not complete when the app ended.
    public func removeFiles(except known: [FormFile]) {
        guard let folder = try? place(),
            let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        else { return }
        let known = Set(known.map(\.id.uuidString) + [Self.file])
        for name in names where !known.contains(name) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    // MARK: - The disk

    private func stored(_ form: ItemForm, _ view: FormView, returns: Int) -> StoredForm {
        StoredForm(subject: subject, inventory: inventory, opened: opened, returns: returns, form: form, view: view)
    }

    private func owns(_ folder: URL) -> Bool {
        Self.owners.withLock { $0[folder] == ObjectIdentifier(self) }
    }

    private func write(_ form: StoredForm) throws {
        guard !state.withLock({ $0.isGone }) else { return }
        let folder = try place()
        guard owns(folder) else { throw CancellationError() }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Self.write(form, in: folder)
        } catch {
            throw Failure.storage
        }
    }

    fileprivate static func read(in folder: URL) -> StoredForm? {
        // parity-ops: none, it reads a file that the app has written
        (try? Data(contentsOf: folder.appending(path: file))).flatMap {
            try? JSONDecoder().decode(StoredForm.self, from: $0)
        }
    }

    fileprivate static func write(_ form: StoredForm, in folder: URL) throws {
        try JSONEncoder().encode(form).write(to: folder.appending(path: file), options: .atomic)
    }
}
