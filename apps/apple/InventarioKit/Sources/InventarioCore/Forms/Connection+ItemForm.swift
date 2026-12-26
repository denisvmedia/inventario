import Foundation
import Synchronization

/// Why a form was not saved although each of its values fits.
public enum FormRefusal: Error, Equatable {
    /// Somebody else has changed the item or the draft in the meantime. The form has their values now, and the changes
    /// of the person on top of them. In the fields of `both`, that hides a change of theirs.
    case changed(both: [FormField])
    /// Only a single piece can be lent out or in service, and the item is.
    case oneUnit
    /// The values are saved, and something is wrong with a file. The others are there.
    case file(Failure)
}

/// What a form needs on its way to the server.
public struct FormErrand: Sendable {
    let inventory: Inventory
    let owner: DataOwner
    let context: FormContext
    /// Where the copy of a file is.
    let copy: @Sendable (FormFile.ID) -> URL
    /// Stores the form before the next step. The app can end between any two of them. An error in it stops the errand.
    let keep: @Sendable (ItemForm) async throws -> Void

    public init(
        inventory: Inventory, owner: DataOwner, context: FormContext, copy: @escaping @Sendable (FormFile.ID) -> URL,
        keep: @escaping @Sendable (ItemForm) async throws -> Void
    ) {
        self.inventory = inventory
        self.owner = owner
        self.context = context
        self.copy = copy
        self.keep = keep
    }
}

extension Connection {
    /// The form for an item or a draft with what the server has.
    public func form(for subject: ItemForm.Subject, in inventory: Inventory) async throws -> ItemForm {
        switch subject {
        case .new(let id): ItemForm(new: id, currency: inventory.currency)
        case .item(let id):
            try ItemForm(item: try await api(OneItem.read, inventory.slug, id), currency: inventory.currency)
        case .draft(let id): try await form(ofDraft: id, in: inventory)
        }
    }

    /// The form for a draft that has become an item in the meantime is that of the item.
    private func form(ofDraft id: ItemDraft.ID, in inventory: Inventory) async throws -> ItemForm {
        var draft = try ItemDraft(try await api(Drafts.read, inventory.slug, id))
        if let item = draft.item { return try await form(for: .item(item), in: inventory) }
        // The server refuses an item whose cover is no photo of the draft, and nobody sees the cover in the form.
        if let cover = draft.values["cover_file_id"]?.text, !cover.isBlank,
            try await !files(ofDraft: id, in: inventory).contains(where: { $0.id == cover && $0.isPicture }) {
            draft.values["cover_file_id"] = nil
        }
        return ItemForm(draft: draft, currency: inventory.currency)
    }

    /// The first files of a draft.
    public func files(ofDraft id: ItemDraft.ID, in inventory: Inventory) async throws -> [Attachment] {
        let query = [
            URLQueryItem(name: "linked_entity_type", value: "draft"), URLQueryItem(name: "linked_entity_id", value: id),
            URLQueryItem(name: "page", value: "1"), URLQueryItem(name: "limit", value: String(PageSize.whole))
        ]
        return try Attachment.list(in: try await api(OneItem.files, inventory.slug, query: query))
    }

    public func addSeller(_ values: [String: String], in inventory: Inventory) async throws -> Seller {
        var attributes = JSONObject()
        for (name, value) in values.sorted(by: { $0.key < $1.key }) { attributes[name] = .text(value.trimmed) }
        let answer = try await api(
            Sellers.create, inventory.slug, body: ["data": ["type": "sellers", "attributes": .object(attributes)]]
        )
        return try Seller(answer["data"])
    }

    /// Saves a form, then its files. Returns the id of the item. After a failure, the next try with the last form of
    /// `errand.keep` goes on where this one has stopped.
    ///
    /// All requests belong to the sign-in of this moment.
    public func save(_ form: ItemForm, _ errand: FormErrand) async throws -> Item.ID {
        let start = try current()
        calls.begin()
        defer { calls.end() }
        var form = form
        if !form.areValuesSaved {
            if form.item == nil {
                try await create(&form, errand, as: start)
            } else {
                try await change(&form, errand, as: start)
            }
        }
        guard let item = form.item else { throw Failure.unexpected }
        try await bringFiles(of: &form, to: item.id, .commodity, errand, as: start)
        return item.id
    }
}

// MARK: - An item that is there

extension Connection {
    private func change(_ form: inout ItemForm, _ errand: FormErrand, as start: SignedIn) async throws {
        guard let item = form.item else { throw Failure.unexpected }
        do {
            try await dropWarranty(of: &form, item, errand, as: start)
            let fields = form.values.fields(in: errand.context, keepsConversion: form.keepsConversion)
            let record = try await rewrite(
                item.id, from: form.item?.revision, in: errand.inventory, as: start
            ) { fields.applied(toWhole: $0) }
            form.saved(as: item.id, record)
        } catch Failure.conflict {
            let record = try await record(of: item.id, in: errand.inventory, as: start)
            let both = form.rebase(on: record, isDraft: false, in: errand.context)
            form.item?.revision = record["revision"]?.int
            try await errand.keep(form)
            // Without a difference, it was this form that has changed the item, and the answer got lost.
            if let both { throw FormRefusal.changed(both: both) }
        } catch Failure.invalidFields where form.getsSeveralPieces {
            try await refuseUnlessHere(item.id, errand)
            throw Failure.invalidFields
        }
        try? await errand.keep(form)
    }

    /// The server takes several pieces of an item only after its warranty is gone, and not in the same request.
    private func dropWarranty(
        of form: inout ItemForm, _ item: ItemForm.Saved, _ errand: FormErrand, as start: SignedIn
    ) async throws {
        guard form.getsSeveralPieces else { return }
        var record = try await record(of: item.id, in: errand.inventory, as: start)
        guard record["revision"]?.int == item.revision else { throw Failure.conflict }
        let hasWarranty = ["warranty_expires_at", "warranty_notes"].contains { record[$0]?.text.isBlank == false }
        guard hasWarranty else { return }
        // Otherwise the warranty would be gone, and the number still refused.
        try await refuseUnlessHere(item.id, errand)
        // From here on, the warranty is only in the form, where it comes back with a single piece.
        (form.base.warranty, form.base.warrantyNotes) = ("", "")
        try await errand.keep(form)
        record["warranty_expires_at"] = .null
        record["warranty_notes"] = ""
        form.item?.revision = try await write(record, to: item.id, in: errand.inventory, as: start)["revision"]?.int
        try await errand.keep(form)
    }

    private func refuseUnlessHere(_ item: Item.ID, _ errand: FormErrand) async throws {
        let activity = try await activity(of: [item], in: errand.inventory)[item]
        if activity?.isLent == true || activity?.isInService == true { throw FormRefusal.oneUnit }
    }
}

// MARK: - The files

extension Connection {
    /// What is wrong with one file only, so that the others can go.
    private static let fileFailures: Set<Failure> = [.invalidFields, .tooLarge, .missing, .storage]

    /// Sends and attaches the files of a form. Each one leaves the form when it is there. What is wrong with a file
    /// comes at the end, and everything else stops the others.
    func bringFiles(
        of form: inout ItemForm, to entity: String, _ kind: UploadTarget.Kind, _ errand: FormErrand,
        as start: SignedIn
    ) async throws {
        let target = UploadTarget(owner: errand.owner, inventory: errand.inventory.slug, entity: entity, kind: kind)
        var first: Failure?
        for file in form.files {
            do {
                if file.attachment != nil {
                    try await attach(file, to: target, as: start)
                } else {
                    try await bring(file, of: &form, to: target, errand, as: start)
                }
                form.files.removeAll { $0.id == file.id }
                try? await errand.keep(form)
                try? FileManager.default.removeItem(at: errand.copy(file.id))
            } catch let failure as Failure where Self.fileFailures.contains(failure) {
                first = first ?? failure
            }
        }
        if let first { throw FormRefusal.file(first) }
    }

    private func attach(_ file: FormFile, to target: UploadTarget, as start: SignedIn) async throws {
        guard let id = file.sent, let link = target.link(isPicture: !file.isDocument) else { return }
        _ = try await call(UploadCalls.attach, [target.inventory, id], as: start, body: link)
    }

    /// Does the same as the upload queue: after a lost answer, it looks for the file on the server first.
    private func bring(
        _ file: FormFile, of form: inout ItemForm, to target: UploadTarget, _ errand: FormErrand, as start: SignedIn
    ) async throws {
        let taken = Set(form.files.filter { $0.id != file.id }.compactMap(\.sent))
        let record = UploadRecord(
            id: file.id, number: 0, target: target, title: file.title, mimeType: file.mimeType,
            isDocument: file.isDocument, sent: file.sent, tried: file.tried
        )
        let last = Mutex(record)
        defer { form.note(last.withLock { $0 }) }
        let save: @Sendable (UploadRecord) async throws -> Void = { [form] record in
            last.withLock { $0 = record }
            var next = form
            next.note(record)
            try await errand.keep(next)
        }
        let upload = UploadTry(
            record: record, asset: errand.copy(file.id), taken: taken, now: { Date() }, save: save
        )
        do {
            try await bring(upload, as: start)
        } catch let problem as UploadProblem {
            throw problem.failure
        }
    }
}

extension ItemForm {
    /// Whether one piece becomes several.
    fileprivate var getsSeveralPieces: Bool { base.count == 1 && !values.hasWarranty }

    fileprivate mutating func note(_ upload: UploadRecord) {
        guard let index = files.firstIndex(where: { $0.id == upload.id }) else { return }
        files[index].sent = upload.sent
        files[index].tried = upload.tried
    }
}
