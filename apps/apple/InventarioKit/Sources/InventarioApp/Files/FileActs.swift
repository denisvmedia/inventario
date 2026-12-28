import Foundation
import InventarioCore
import SwiftUI

/// What a person can do with a file in a list.
enum FileAction: Hashable {
    /// Opens what the file is attached to.
    case open(Attachment.Link)
    /// Looks for items on the file.
    case scan
    case edit
    /// Attaches the file to an item.
    case attach
    /// Begins to select files, with this one as the first.
    case select
    /// Takes the file away from the place whose page shows it.
    case unlink
    case trash
}

extension Attachment {
    /// The entries of the menu of a file, in groups. `others` is what the file belongs to, without the place whose page
    /// shows it. `isInPlace` says that there is such a page. A person who may only look gets the ways to the others.
    func actions(others: [Link], canWrite: Bool, isInPlace: Bool = false) -> [[FileAction]] {
        var changes: [FileAction] = []
        if canBeScanned { changes.append(.scan) }
        changes.append(.edit)
        // The server attaches no backup to an item.
        if !isBackup { changes.append(.attach) }
        if !isInPlace { changes.append(.select) }
        let groups = canWrite ? [changes, isInPlace ? [.unlink, .trash] : [.trash]] : []
        return ([others.map(FileAction.open)] + groups).filter { !$0.isEmpty }
    }
}

/// What the menu of a file changes on the server.
protocol FileWriting: Sendable {
    func moveToTrash(file: Attachment.ID, in inventory: Inventory) async throws
    func moveToTrash(files: [Attachment.ID], in inventory: Inventory) async -> ChangeResult
    func changeTags(
        ofFiles files: [Attachment.ID], added: [String], removed: [String], in inventory: Inventory
    ) async -> ChangeResult
    func attach(_ file: Attachment, to target: UploadTarget) async throws
    func startReview(of file: Attachment.ID, key: String, in inventory: Inventory) async throws -> String
}

extension Connection: FileWriting {}

/// Something that a person has to agree to before it happens to a file.
struct FileQuestion {
    enum Subject { case scan, unlink, trash }

    let subject: Subject
    let file: Attachment
}

/// The changes to the files of one list, one file at a time.
@Observable
final class FileActs {
    enum Form: Identifiable {
        case edit(Attachment)
        /// The choice of the item that gets the file.
        case item(Attachment)

        var id: String {
            switch self {
            case .edit(let file): "edit \(file.id)"
            case .item(let file): "item \(file.id)"
            }
        }
    }

    var form: Form?
    var question: FileQuestion?
    /// The files with a change under way.
    private(set) var busy: Set<Attachment.ID> = []

    /// The names under which the server knows the reviews that were begun. An answer can get lost, and the next try
    /// with the same name does not start a second review.
    @ObservationIgnored private var reviews: [Attachment.ID: String] = [:]
    @ObservationIgnored private let workspace: Workspace
    @ObservationIgnored private let service: any FileWriting
    @ObservationIgnored private let unlinkFromPlace: ((Attachment) async throws -> Void)?

    /// `unlink` takes a file away from the place whose page has the list.
    init(
        in workspace: Workspace, service: (any FileWriting)? = nil, unlink: ((Attachment) async throws -> Void)? = nil
    ) {
        self.workspace = workspace
        self.service = service ?? workspace.connection
        unlinkFromPlace = unlink
    }

    /// Begins what needs a question or a form. The list does the others itself.
    func begin(_ action: FileAction, with file: Attachment) {
        switch action {
        case .scan: question = FileQuestion(subject: .scan, file: file)
        case .unlink: question = FileQuestion(subject: .unlink, file: file)
        case .trash: question = FileQuestion(subject: .trash, file: file)
        case .edit: form = .edit(file)
        case .attach: form = .item(file)
        case .open, .select: break
        }
    }

    /// Does what the person has agreed to. `open` gets the way to the review of a scan.
    func agree(to question: FileQuestion, banners: Banners?, open: @escaping (Route) -> Void) {
        switch question.subject {
        case .scan: scan(question.file, banners: banners, open: open)
        case .unlink: unlink(question.file, banners: banners)
        case .trash: moveToTrash(question.file, banners: banners)
        }
    }

    private func scan(_ file: Attachment, banners: Banners?, open: @escaping (Route) -> Void) {
        let key = reviews[file.id] ?? UUID().uuidString
        reviews[file.id] = key
        run(file, banners) { [service, workspace] in
            try await service.startReview(of: file.id, key: key, in: workspace.inventory)
        } onSuccess: { [self] review in
            reviews[file.id] = nil
            open(.batch(id: review))
        } text: { failure in
            // The usual words for these are about the photos of an item and about a form.
            switch failure {
            case .scanUnavailable: .Files.scanNotSetUp
            case .scanFailed, .tooLarge, .invalidFields: .Files.batchScanFailed
            default: failure.text
            }
        }
    }

    func unlink(_ file: Attachment, banners: Banners?) {
        guard let unlinkFromPlace else { return }
        run(file, banners) { try await unlinkFromPlace(file) }
    }

    func moveToTrash(_ file: Attachment, banners: Banners?) {
        run(file, banners) { [service, workspace] in
            try await service.moveToTrash(file: file.id, in: workspace.inventory)
        } onSuccess: { _ in
            banners?.show(file.isBackup ? .Files.deleted : .Item.movedToTrash)
        }
    }

    func attach(_ file: Attachment, to item: Item.ID, banners: Banners?) {
        run(file, banners) { [service, workspace] in
            try await service.attach(file, to: workspace.target(item))
        } onSuccess: { _ in
            banners?.show(.Account.changesSaved)
        } text: { failure in
            // The item is gone. There is nothing that a person could correct.
            (failure == .invalidFields ? .missing : failure).text
        }
    }

    /// The list can be gone when the server answers, so a banner tells a failure.
    private func run<Answer>(
        _ file: Attachment, _ banners: Banners?, _ request: @escaping () async throws -> Answer,
        onSuccess: @escaping (Answer) -> Void = { _ in },
        text: @escaping (Failure) -> LocalizedStringResource = \.text
    ) {
        guard busy.insert(file.id).inserted else { return }
        Task {
            defer { busy.remove(file.id) }
            do {
                onSuccess(try await request())
                workspace.reload()
            } catch {
                if let failure = error as? Failure { banners?.show(text(failure)) }
            }
        }
    }
}
