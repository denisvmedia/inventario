import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct FileActsTests {
    private let service = StubFileServer()
    private let banners = Banners()

    private func acts() async throws -> (FileActs, Workspace) {
        let workspace = try await Workspace.sample()
        return (FileActs(in: workspace, service: service), workspace)
    }

    private func file(
        _ type: String = "image/jpeg", links: [(type: String, id: String)] = []
    ) throws -> InventarioCore.Attachment {
        try .sample("1", type: type, links: links)
    }

    // MARK: - The menu

    /// What the menu of a file has, a group in each text.
    private func menu(
        _ file: InventarioCore.Attachment, canWrite: Bool = true, isInPlace: Bool = false
    ) -> [String] {
        file.actions(others: file.owners, canWrite: canWrite, isInPlace: isInPlace).map { group in
            group.map { action in
                if case .open(let owner) = action { "open \(owner.entityId)" } else { "\(action)" }
            }
            .joined(separator: " ")
        }
    }

    @Test(arguments: [
        ("image/jpeg", ["scan edit attach select", "trash"]), ("application/pdf", ["scan edit attach select", "trash"]),
        ("image/heic", ["edit attach select", "trash"]), ("text/plain", ["edit attach select", "trash"])
    ])
    func onlyAPhotoOrADocumentCanBeScanned(type: String, expected: [String]) throws {
        #expect(menu(try file(type)) == expected)
    }

    @Test
    func theMenuLeadsToWhatTheFileBelongsTo() throws {
        let file = try file("text/plain", links: [("commodity", "7"), ("area", "kitchen")])
        #expect(menu(file) == ["open 7 open kitchen", "edit attach select", "trash"])
    }

    @Test
    func aViewerGetsOnlyTheWays() throws {
        #expect(menu(try file(links: [("commodity", "7")]), canWrite: false) == ["open 7"])
        #expect(menu(try file(), canWrite: false) == [])
    }

    @Test
    func aBackupIsAttachedToNothing() throws {
        let backup = try file("application/xml", links: [("export", "3")])
        #expect(menu(backup) == ["edit select", "trash"])
        let question = FileQuestion(subject: .trash, file: backup)
        #expect(String(localized: question.button) == "Delete for good")
        #expect(String(localized: question.text).contains("does not go to Trash"))
    }

    @Test
    func aPlaceCanLoseAFile() throws {
        #expect(menu(try file(), isInPlace: true) == ["scan edit attach", "unlink trash"])
    }

    // MARK: - The changes

    /// The answer to the first try can get lost, and the server has to know the second one.
    @Test
    func aSecondTryStartsNoSecondReview() async throws {
        let (acts, workspace) = try await acts()
        let file = try file()
        var opened: [Route] = []
        func scan() async throws {
            acts.agree(to: .init(subject: .scan, file: file), banners: banners) { opened.append($0) }
            try await wait { acts.busy.isEmpty }
        }
        service.change { $0.failure = .network }
        try await scan()
        #expect(banners.current?.text == Failure.network.text)
        #expect(opened.isEmpty)

        service.change { $0.failure = nil }
        try await scan()
        #expect(opened == [.batch(id: "review of 1")])
        #expect(workspace.version == 1)
        #expect(Set(service.now.keys).count == 1)

        // The next one is new.
        try await scan()
        #expect(Set(service.now.keys).count == 2)
    }

    @Test
    func aSecondTapDoesNothing() async throws {
        let (acts, _) = try await acts()
        let (file, hold) = (try file(), Hold())
        service.change { $0.before = hold.wait }
        for _ in 0..<2 { acts.agree(to: .init(subject: .scan, file: file), banners: banners) { _ in } }
        try await wait { service.now.changes.count == 1 }
        #expect(acts.busy == ["1"])
        hold.end()
        try await wait { acts.busy.isEmpty }
        #expect(service.now.changes == [.review("1")])
    }

    /// The usual texts are about the photos of an item and about a form.
    @Test(arguments: [
        (Failure.scanUnavailable, "Recognition is not set up"), (.tooLarge, "This file could not be scanned"),
        (.invalidFields, "This file could not be scanned"), (.rateLimited, "Too many attempts")
    ])
    func aRefusedScanSaysWhy(failure: Failure, text: String) async throws {
        let (acts, _) = try await acts()
        service.change { $0.failure = failure }
        acts.agree(to: .init(subject: .scan, file: try file()), banners: banners) { _ in }
        try await wait { acts.busy.isEmpty }
        let shown = try #require(banners.current).text
        #expect(String(localized: shown).hasPrefix(text))
    }

    @Test
    func aFileGoesToTrashAndABackupIsDeleted() async throws {
        let (acts, workspace) = try await acts()
        acts.moveToTrash(try file(), banners: banners)
        try await wait { acts.busy.isEmpty }
        #expect(service.now.changes == [.trashed(["1"])])
        #expect(banners.current.map { String(localized: $0.text) } == "Moved to Trash")
        #expect(workspace.version == 1)

        acts.moveToTrash(try file(links: [("export", "3")]), banners: banners)
        try await wait { acts.busy.isEmpty }
        #expect(banners.current.map { String(localized: $0.text) } == "Deleted")
    }

    @Test
    func aFileIsAttachedToAnItemThatIsThere() async throws {
        let (acts, workspace) = try await acts()
        acts.attach(try file(), to: "7", banners: banners)
        try await wait { acts.busy.isEmpty }
        #expect(service.now.changes == [.attached("1", item: "7")])
        #expect(workspace.version == 1)

        service.change { $0.failure = .invalidFields }
        acts.attach(try file(), to: "gone", banners: banners)
        try await wait { acts.busy.isEmpty }
        #expect(banners.current?.text == Failure.missing.text)
    }
}
