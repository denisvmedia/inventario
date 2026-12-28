/// What the server has found on files that were scanned for items. All members of the inventory share it, and what each
/// of them chooses in it.
public struct ScanReview: Sendable, Equatable, Identifiable {
    /// A thing that can become a draft.
    public struct Candidate: Sendable, Equatable, Identifiable {
        public let id: String
        /// Blank when the server could not read one.
        public let name: String
        /// Whether it becomes a draft with the next ones.
        public var isChosen: Bool
        /// The draft that it has become. It can be gone by now.
        public let draft: ItemDraft.ID?
        /// Whether the server could not make a draft of it the last time.
        public let hasFailed: Bool
    }

    /// Files that the server has read together without a result.
    public struct Unread: Sendable, Equatable {
        /// The names of the files that are still there.
        public let files: [String]
        /// Whether the server has read them and there is no item on them.
        public let isWithoutItems: Bool
    }

    public let id: String
    /// Whether some of the files still wait for the scan.
    public let isProcessing: Bool
    public var candidates: [Candidate]
    public let unread: [Unread]

    /// What a person can still decide about.
    public var open: [Candidate] { candidates.filter { $0.draft == nil } }
    /// Whether something is chosen that the server could not make a draft of.
    public var hasFailedDrafts: Bool { candidates.contains { $0.hasFailed && $0.isChosen } }

    /// Whether the same drafts would come out of both.
    func isSameChoice(as other: ScanReview) -> Bool {
        isProcessing == other.isProcessing && candidates == other.candidates
    }

    /// Whether the drafts that were made since `earlier` are the ones that were chosen there. A draft that the server
    /// could not make may be missing.
    func hasDrafts(chosenIn earlier: ScanReview) -> Bool {
        let old = Set(earlier.candidates.filter { $0.draft != nil }.map(\.id))
        let chosen = Set(earlier.open.filter(\.isChosen).map(\.id))
        let made = Set(candidates.filter { $0.draft != nil }.map(\.id)).subtracting(old)
        let failed = Set(candidates.filter(\.hasFailed).map(\.id))
        return made.isSubset(of: chosen) && chosen.subtracting(made).isSubset(of: failed)
    }
}

// MARK: - Reading

extension ScanReview.Candidate: WireModel {
    enum Field: String, CaseIterable {
        case fields, outcome
        case isChosen = "selected"
        case draft = "draft_id"
    }

    enum GuessField: String {
        case value
    }

    static let schemas = [
        WireSchema("models.IntakeCandidate", Field.allCases),
        WireSchema("models.IntakeFieldGuess", [GuessField.value])
    ]

    /// `row` has the fields itself, and the id of the record is `id`.
    init(_ row: JSONValue, id: String) {
        self.id = id
        name = row[Field.fields]["name"][GuessField.value].text.trimmed
        isChosen = row[Field.isChosen].flag ?? false
        draft = row[Field.draft].text.isBlank ? nil : row[Field.draft].text
        hasFailed = row[Field.outcome].text == "failed"
    }
}

extension ScanReview.Unread: WireModel {
    enum Field: String, CaseIterable {
        case status, files
        case error = "error_code"
    }

    enum FileField: String {
        case title, path
    }

    static let schemas = [
        WireSchema("jsonapi.IntakeSourceView", Field.allCases),
        WireSchema("jsonapi.IntakeSourceFile", [FileField.title, .path])
    ]

    /// Nil for files that were read, or that still wait for it.
    init?(_ row: JSONValue) {
        guard row[Field.status].text == "failed" else { return nil }
        files = row[Field.files].list.compactMap { file in
            [file[FileField.title].text, file[FileField.path].text].first { !$0.isBlank }
        }
        isWithoutItems = row[Field.error].text == "no_details"
    }
}

extension ScanReview: WireModel {
    enum Field: String, CaseIterable {
        case state, candidates, sources
    }

    static let schemas = [WireSchema("jsonapi.IntakeSessionDetailAttrs", Field.allCases)]

    /// `answer` is the one about a single review.
    init(_ answer: JSONValue) throws(Failure) {
        let row = answer["data"], data = row["attributes"]
        id = try row.needed("id")
        isProcessing = try data.needed(Field.state) == "processing"
        var candidates: [Candidate] = []
        for row in data[Field.candidates].list { candidates.append(Candidate(row, id: try row.needed("id"))) }
        self.candidates = candidates
        unread = data[Field.sources].list.compactMap(Unread.init)
    }
}
