import Foundation

/// How a form becomes a draft and then an item.
extension Connection {
    /// Saves a form as a draft in the inbox, then its files.
    public func saveDraft(_ form: ItemForm, _ errand: FormErrand) async throws {
        let start = try current()
        calls.begin()
        defer { calls.end() }
        var form = form
        try await retrying(&form, errand, as: start) { form in
            let old = form.draft
            var draft = if let old { old } else { try await self.newDraft(&form, errand, as: start) }
            let values = self.draftValues(of: form, errand)
            // An earlier request without an answer can have made it, and then it has the values of that time.
            if old != nil || draft.values != values {
                draft = try ItemDraft(
                    try await self.call(
                        Drafts.save, [errand.inventory.slug, draft.id], as: start,
                        body: ["data": [
                            "type": "commodity_drafts", "id": .text(draft.id),
                            "attributes": ["revision": .number(JSONNumber(draft.revision)), "values": .object(values)]
                        ]]
                    )
                )
            }
            form.draft = draft
            form.base = form.values
            try await errand.keep(form)
        }
        if let draft = form.draft {
            try await bringFiles(of: &form, to: draft.id, .draft, errand, as: start)
        } else if let item = form.item {
            // Somebody has finished the draft with the same values.
            try await bringFiles(of: &form, to: item.id, .commodity, errand, as: start)
        }
    }

    /// The refusals after which there is certainly no item.
    private static let refusals: Set<Failure> = [.invalidFields, .conflict, .missing, .tooLarge]
    /// The same for the first request. A later one says nothing about those before it.
    private static let firstRefusals = refusals.union([.forbidden, .rateLimited])

    func create(_ form: inout ItemForm, _ errand: FormErrand, as start: SignedIn) async throws {
        try await retrying(&form, errand, as: start) { form in
            let draft = if let draft = form.draft { draft } else {
                try await self.newDraft(&form, errand, as: start)
            }
            let isFirst = !form.isPromoting
            form.isPromoting = true
            do {
                try await errand.keep(form)
            } catch {
                // Nothing has left the device.
                form.isPromoting = !isFirst
                try? await errand.keep(form)
                throw error
            }
            do {
                let answer = try await self.promote(draft, form, errand, as: start)
                form.saved(as: try answer["data"].needed("id"), answer["data"]["attributes"].object)
            } catch let failure as Failure where (isFirst ? Self.firstRefusals : Self.refusals).contains(failure) {
                form.isPromoting = false
                try? await errand.keep(form)
                throw failure
            }
            // The item is there. Without this note, the next start sends the same request and gets the same item.
            try? await errand.keep(form)
        }
    }

    private func promote(
        _ draft: ItemDraft, _ form: ItemForm, _ errand: FormErrand, as start: SignedIn
    ) async throws -> JSONValue {
        let fields = form.values.fields(in: errand.context, keepsConversion: form.keepsConversion)
        let record = fields.new(type: form.values.type, currency: errand.context.currency, draft: draft.values)
        return try await call(
            Drafts.promote, [errand.inventory.slug, draft.id], as: start,
            body: [
                "data": ["type": "commodities", "attributes": .object(record)],
                "meta": ["revision": .number(JSONNumber(draft.revision)), "promotion_key": .text(form.itemKey)]
            ]
        )
    }

    private func newDraft(
        _ form: inout ItemForm, _ errand: FormErrand, as start: SignedIn
    ) async throws -> ItemDraft {
        // The key has to be on the device before the server has it.
        try await errand.keep(form)
        let draft = try ItemDraft(
            try await call(
                Drafts.create, [errand.inventory.slug], as: start,
                body: ["data": [
                    "type": "commodity_drafts",
                    "attributes": [
                        "client_key": .text(form.draftKey), "values": .object(draftValues(of: form, errand))
                    ]
                ]]
            )
        )
        form.draft = draft
        try await errand.keep(form)
        return draft
    }

    private nonisolated func draftValues(of form: ItemForm, _ errand: FormErrand) -> JSONObject {
        form.values.fields(in: errand.context, keepsConversion: form.keepsConversion)
            .draft(type: form.values.type, existing: form.draft?.values ?? JSONObject())
    }

    /// Does `work`, and finds out what has happened when the server says that the draft is not the one that the form
    /// knows. Without a change that the person has to see, it does `work` once more.
    private func retrying(
        _ form: inout ItemForm, _ errand: FormErrand, as start: SignedIn,
        _ work: (inout ItemForm) async throws -> Void
    ) async throws {
        do {
            return try await work(&form)
        } catch let failure as Failure where failure == .conflict || failure == .missing {
            guard try await catchUp(&form, after: failure, errand, as: start) else { throw failure }
        }
        if !form.areValuesSaved { try await work(&form) }
    }

    /// Whether another try makes sense. Throws what the person has to know first.
    private func catchUp(
        _ form: inout ItemForm, after failure: Failure, _ errand: FormErrand, as start: SignedIn
    ) async throws -> Bool {
        var found: ItemDraft?
        if let draft = form.draft, failure == .conflict {
            do {
                found = try ItemDraft(try await call(Drafts.read, [errand.inventory.slug, draft.id], as: start))
            } catch Failure.missing {}
        } else if form.draft == nil, failure == .missing {
            // The inventory itself is gone.
            return false
        }
        guard let found else {
            // Somebody has deleted the draft. No item was made from it, so it is safe to begin anew.
            form.startOver()
            try await errand.keep(form)
            return true
        }
        let both: [FormField]?
        if let item = found.item {
            // Somebody has finished the draft, so the form goes on with that item.
            let record: JSONObject
            do {
                record = try await self.record(of: item, in: errand.inventory, as: start)
            } catch Failure.missing {
                // They have deleted the item, too. The next try makes another one.
                form.startOver()
                try await errand.keep(form)
                throw Failure.missing
            }
            both = form.rebase(on: record, isDraft: false, in: errand.context)
            form.item = ItemForm.Saved(id: item, revision: record["revision"]?.int)
            form.draft = nil
        } else {
            both = form.rebase(on: found.values, isDraft: true, in: errand.context)
            form.draft = found
        }
        form.isPromoting = false
        try await errand.keep(form)
        if let both { throw FormRefusal.changed(both: both) }
        return true
    }
}
