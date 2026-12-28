import InventarioCore
import Observation
import SwiftUI

/// A change to all files that the person has selected.
@Observable
final class FileSelectionActs {
    private(set) var isBusy = false
    /// Why the server did not get to all files.
    private(set) var failure: Failure?

    @ObservationIgnored private let list: FileList
    @ObservationIgnored private let workspace: Workspace
    @ObservationIgnored private let service: any FileWriting

    init(_ list: FileList, in workspace: Workspace, service: (any FileWriting)? = nil) {
        self.list = list
        self.workspace = workspace
        self.service = service ?? workspace.connection
    }

    /// Whether files are among the selected ones that do not go to Trash.
    var hasBackups: Bool { list.selected.contains(where: \.isBackup) }

    func begin() { failure = nil }

    /// `onEnd` gets the files that stayed as they were.
    func changeTags(_ changes: TagChanges, onEnd: @escaping (Refusals?) -> Void) {
        run(onEnd: onEnd) { [service, workspace] files in
            await service.changeTags(
                ofFiles: files, added: changes.added, removed: changes.removed, in: workspace.inventory
            )
        }
    }

    func moveToTrash(onEnd: @escaping (Refusals?) -> Void) {
        run(onEnd: onEnd) { [service, workspace] in await service.moveToTrash(files: $0, in: workspace.inventory) }
    }

    private func run(
        onEnd: @escaping (Refusals?) -> Void, _ change: @escaping ([Attachment.ID]) async -> ChangeResult
    ) {
        let files = list.selected
        guard !isBusy, !files.isEmpty else { return }
        isBusy = true
        failure = nil
        Task {
            let result = await change(files.map(\.id))
            isBusy = false
            failure = result.failure
            if result.failure == nil {
                list.selection.end()
                onEnd(refusals(result, of: files))
            } else {
                // The next try is for the rest.
                list.selection.choose(list.selection.ids.subtracting(result.changed))
            }
            workspace.reload()
        }
    }

    /// The server does not always say the name, and the person has seen it.
    private func refusals(_ result: ChangeResult, of files: [Attachment]) -> Refusals? {
        guard !result.refused.isEmpty else { return nil }
        let names = Dictionary(files.map { ($0.id, $0.title) }) { first, _ in first }
        return Refusals(
            title: .Files.filesNotChanged(result.refused.count),
            rows: result.refused.map { Refusals.Row(name: names[$0.id] ?? $0.name, reason: $0.reason) }
        )
    }
}

/// The bar for the selected files, and what its buttons open.
struct FileSelectionLayer: ViewModifier {
    private enum Sheet: Identifiable {
        case tags
        case refusals(Refusals)

        var id: String {
            switch self {
            case .tags: "tags"
            case .refusals: "refusals"
            }
        }
    }

    @Environment(Banners.self) private var banners: Banners?
    @State private var sheet: Sheet?
    @State private var asksForTrash = false
    let list: FileList
    let acts: FileSelectionActs

    func body(content: Content) -> some View {
        content
            .selectionBar(list.selection, isBusy: acts.isBusy, selectAll: selectAll, actions: [
                SelectionAction(id: "change-tags", title: .Bulk.changeTags, symbol: "tag") {
                    acts.begin()
                    sheet = .tags
                },
                SelectionAction(id: "trash-selected", title: .Items.moveToTrash, symbol: "trash", role: .destructive) {
                    asksForTrash = true
                }
            ])
            .alert(Text(.Items.moveToTrash), isPresented: $asksForTrash) {
                Button(.Items.moveToTrash, role: .destructive) { acts.moveToTrash { ended($0, .Item.movedToTrash) } }
                    .accessibilityIdentifier("confirm")
                Button(.Common.cancel, role: .cancel) {}
            } message: {
                Text(verbatim: question)
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .tags:
                    TagChangeSheet(
                        count: count, tags: list.tags, isBusy: acts.isBusy, failure: acts.failure
                    ) { changes in
                        acts.changeTags(changes) { ended($0, .Account.changesSaved) }
                    }
                case .refusals(let refusals): RefusalSheet(refusals: refusals)
                }
            }
            // The sheet for the tags says it itself.
            .onChange(of: acts.failure) { if sheet == nil, let failure = $1 { banners?.show(failure.text) } }
    }

    private var count: LocalizedStringResource { .Files.fileCount(list.selection.ids.count) }

    private var question: String {
        let question = String(localized: .Bulk.trashItemsConfirmation(String(localized: count)))
        return acts.hasBackups ? "\(question) \(String(localized: .Files.trashWithBackups))" : question
    }

    private func selectAll() { list.selection.choose(Set((list.rows ?? []).map(\.id))) }

    private func ended(_ refusals: Refusals?, _ done: LocalizedStringResource) {
        sheet = refusals.map(Sheet.refusals)
        if refusals == nil { banners?.show(done) }
    }
}
