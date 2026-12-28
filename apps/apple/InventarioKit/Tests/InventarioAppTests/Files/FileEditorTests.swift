import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct FileEditorTests {
    private let service = StubFileServer()
    private let stored = FileDetails(title: "Scan", description: "Page 1", tags: ["receipt"], kind: .documents)

    private func editor() throws -> FileEditor {
        // With a title the form is complete before it is loaded.
        FileEditor(try .sample("1", title: "Scan"), in: .sample("home"), service: service)
    }

    /// The server deletes what the form does not send, so nothing is saved before the form knows it.
    @Test
    func nothingIsSavedBeforeTheFileIsLoaded() async throws {
        let editor = try editor()
        #expect(editor.details.isComplete)
        editor.save { _ in Issue.record("It is saved") }
        await editor.load()
        #expect(editor.failure == .missing)
        #expect(!editor.canSave)
        #expect(!editor.submission.isBusy)
        #expect(service.now.changes.isEmpty)

        service.change { [stored] in
            ($0.details, $0.tags) = (.success(stored), .success([.sample("receipt", "Receipt")]))
        }
        await editor.load()
        #expect(editor.failure == nil)
        #expect(editor.details == stored)
        #expect(editor.tagNames == "Receipt")
        #expect(editor.canSave)
        #expect(!editor.isEdited)
    }

    @Test(arguments: [true, false])
    func theWholeFormIsSaved(takesKind: Bool) async throws {
        service.change { [stored] in ($0.details, $0.takesKind) = (.success(stored), takesKind) }
        let editor = try editor()
        await editor.load()
        editor.details.title = "Invoice"
        editor.details.kind = .other
        editor.toggle("receipt")
        editor.add("New tag")
        #expect(editor.isEdited)
        var answers: [Bool] = []
        editor.save { answers.append($0) }
        try await wait { !editor.submission.isBusy }
        #expect(answers == [takesKind])
        #expect(
            service.now.changes
                == [.saved(FileDetails(title: "Invoice", description: "Page 1", tags: ["New tag"], kind: .other))]
        )
    }

    @Test
    func aRefusalStaysUntilTheFormChanges() async throws {
        service.change { [stored] in $0.details = .success(stored) }
        let editor = try editor()
        await editor.load()
        service.change { $0.failure = .server }
        editor.save { _ in Issue.record("It is saved") }
        try await wait { !editor.submission.isBusy }
        #expect(editor.submission.failure == .server)
        editor.details.title = " "
        #expect(!editor.canSave)
        editor.add("a")
        #expect(editor.submission.failure == nil)
    }

    /// Without the tags the person can still see and change the rest.
    @Test
    func missingTagsAreNoFailure() async throws {
        service.change { [stored] in ($0.details, $0.tags) = (.success(stored), .failure(.network)) }
        let editor = try editor()
        await editor.load()
        #expect(editor.canSave)
        #expect(editor.tagNames == "receipt")
    }
}
