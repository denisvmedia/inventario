import InventarioCore
import Observation

/// What the form for a file asks the server for.
protocol FileEditing: Sendable {
    func details(of file: Attachment.ID, in inventory: Inventory) async throws -> FileDetails
    func fileTags(of inventory: Inventory) async throws -> [ItemTag]
    func save(_ details: FileDetails, of file: Attachment.ID, in inventory: Inventory) async throws -> Bool
}

extension Connection: FileEditing {}

/// The form for the title, the description, the tags and the kind of a file.
@Observable
final class FileEditor {
    /// What is in the form. Before the server has answered, it has what the list knows.
    var details: FileDetails
    /// The tags to choose from. Without them the person can still type one.
    private(set) var tags: [ItemTag] = []
    /// Whether the form has what is on the server. A change before that would delete the description and the tags.
    private(set) var isLoaded = false
    /// Why the form is not loaded.
    private(set) var failure: Failure?
    let submission = Submission()

    private var stored: FileDetails
    @ObservationIgnored private let file: Attachment.ID
    @ObservationIgnored private let inventory: Inventory
    @ObservationIgnored private let service: any FileEditing

    init(_ file: Attachment, in inventory: Inventory, service: any FileEditing) {
        self.file = file.id
        self.inventory = inventory
        self.service = service
        let known = FileDetails(title: file.title, kind: file.kind)
        (details, stored) = (known, known)
    }

    var isEdited: Bool { isLoaded && details != stored }
    var canSave: Bool { isLoaded && details.isComplete }

    func load() async {
        guard !isLoaded else { return }
        failure = nil
        async let known = try? service.fileTags(of: inventory)
        do {
            let details = try await service.details(of: file, in: inventory)
            (self.details, stored, isLoaded) = (details, details, true)
        } catch {
            if !Task.isCancelled { failure = error as? Failure ?? .unexpected }
        }
        tags = await known ?? tags
    }

    /// The names of the chosen tags.
    var tagNames: String { details.tags.map(tags.label).joined(separator: ", ") }

    func add(_ tag: String) {
        if !details.tags.contains(tag) { details.tags.append(tag) }
        submission.reset()
    }

    func toggle(_ tag: String) {
        if details.tags.contains(tag) { details.tags.removeAll { $0 == tag } } else { add(tag) }
        submission.reset()
    }

    /// `onSaved` gets whether the server has taken the kind, too.
    func save(onSaved: @escaping (Bool) -> Void) {
        guard canSave else { return }
        submission.run { [service, details, file, inventory] in
            try await service.save(details, of: file, in: inventory)
        } onSuccess: {
            onSaved($0)
        }
    }
}
