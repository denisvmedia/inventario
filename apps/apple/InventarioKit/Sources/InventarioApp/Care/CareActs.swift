import InventarioCore
import SwiftUI

/// What the app changes in the records of an item.
protocol CareWriting: Sendable {
    func add(_ fields: CareFields, toItem item: Item.ID, in inventory: Inventory) async throws
    func change(
        _ record: CareRecord, to fields: CareFields, ofItem item: Item.ID, in inventory: Inventory
    ) async throws
    func delete(_ record: CareRecord, ofItem item: Item.ID, in inventory: Inventory) async throws
    func finish(_ finish: CareFinish, ofItem item: Item.ID, in inventory: Inventory) async throws
}

extension Connection: CareWriting {}

/// What a sheet about the records of an item is for.
enum CareStep {
    /// Nil when only the server knows how many pieces the entry has.
    case add(CareKind, pieces: Int?)
    case edit(CareRecord)
    case finish(CareRecord)
}

/// What a person can do with the records of an item, on its page and in the Activity tab.
@Observable
final class CareActs {
    /// A sheet over the page.
    struct Form: Identifiable {
        let id = UUID()
        let item: Item.ID
        let step: CareStep
    }

    struct Unwanted {
        let record: CareRecord
        let item: Item.ID
    }

    var form: Form?
    /// The record that goes away when the person agrees.
    var unwanted: Unwanted?
    /// The deletion has no form that could show a failure, so a banner tells it.
    let removal = Submission()

    @ObservationIgnored private let workspace: Workspace
    @ObservationIgnored private let banners: Banners?
    @ObservationIgnored private let service: any CareWriting

    init(in workspace: Workspace, banners: Banners?, service: (any CareWriting)? = nil) {
        self.workspace = workspace
        self.banners = banners
        self.service = service ?? workspace.connection
    }

    func open(_ step: CareStep, of item: Item.ID) { form = Form(item: item, step: step) }

    /// Saves what is in a form. `record` is the one that it began with, or nil for a new one.
    func save(_ fields: CareFields, over record: CareRecord?, of item: Item.ID) async throws {
        try await send { [service, workspace] in
            if let record {
                try await service.change(record, to: fields, ofItem: item, in: workspace.inventory)
            } else {
                try await service.add(fields, toItem: item, in: workspace.inventory)
            }
        }
    }

    func finish(_ finish: CareFinish, of item: Item.ID) async throws {
        try await send { [service, workspace] in
            do {
                try await service.finish(finish, ofItem: item, in: workspace.inventory)
            } catch Failure.conflict where !finish.changesCost {
                // The item is back already: somebody was faster, or the answer to an earlier try got lost. A cost
                // that the person has entered is not on the server then, so they have to know.
            }
        }
    }

    func remove(_ record: CareRecord, of item: Item.ID) async throws {
        try await send { [service, workspace] in
            do {
                try await service.delete(record, ofItem: item, in: workspace.inventory)
            } catch Failure.missing {
                // As above.
            }
        }
    }

    /// Removes a record from outside of its form.
    func delete(_ record: CareRecord, of item: Item.ID) {
        removal.run { [self] in
            try await remove(record, of: item)
        } onSuccess: {
        } onFailure: { [banners] in
            banners?.show($0.text)
        }
    }

    /// The page behind a form shows what is there now, also when the server has refused the form because of it.
    private func send(_ request: () async throws -> Void) async throws {
        do {
            try await request()
        } catch let failure as Failure where failure == .conflict || failure == .missing {
            workspace.reload()
            throw failure
        }
        workspace.reload()
    }
}

/// Shows the forms and the question of `CareActs`.
struct CareLayer: ViewModifier {
    @Bindable var acts: CareActs
    let workspace: Workspace

    func body(content: Content) -> some View {
        content
            .sheet(item: $acts.form) { form in
                switch form.step {
                case .add(let kind, let pieces):
                    NewCareSheet(kind: kind, item: form.item, pieces: pieces, workspace: workspace) {
                        try await acts.save($0, over: nil, of: form.item)
                    }
                case .edit(let record):
                    CareSheet(record, currency: workspace.inventory.currency) {
                        try await acts.save($0, over: record, of: form.item)
                    } delete: {
                        try await acts.remove(record, of: form.item)
                    }
                case .finish(let record):
                    FinishSheet(record, currency: workspace.inventory.currency) {
                        try await acts.finish($0, of: form.item)
                    }
                }
            }
            .alert(
                Text(acts.unwanted?.record.kind.deleteLabel ?? .Common.delete),
                isPresented: Binding { acts.unwanted != nil } set: { _ in acts.unwanted = nil },
                presenting: acts.unwanted
            ) { unwanted in
                Button(.Common.delete, role: .destructive) { acts.delete(unwanted.record, of: unwanted.item) }
                    .accessibilityIdentifier("confirm-delete")
                Button(.Common.cancel, role: .cancel) {}
            } message: { unwanted in
                Text(.Care.deleteRecordConfirmation(unwanted.record.fields.name))
            }
    }
}
