import Foundation
import Synchronization
import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct CareActsTests {
    private let writer = StubCareWriter()
    private let banners = Banners()

    private func acts() async throws -> (acts: CareActs, workspace: Workspace) {
        let workspace = try await Workspace.sample()
        return (CareActs(in: workspace, banners: banners, service: writer), workspace)
    }

    @Test
    func aSavedRecordLoadsThePageAgain() async throws {
        let (acts, workspace) = try await acts()
        let version = workspace.version
        let record = try CareRecord.sample(.loans, ["borrower_name": "Anna"])

        try await acts.save(record.fields, over: nil, of: "1")
        try await acts.save(record.fields, over: record, of: "1")

        #expect(writer.calls == ["add loans to 1", "change r1 of 1"])
        #expect(workspace.version == version + 2)
    }

    /// Somebody else has changed the item meanwhile. The form stays with the failure, and the page shows what is there.
    @Test(arguments: [Failure.conflict, .missing])
    func aRefusalLoadsThePageAgainAndIsTold(failure: Failure) async throws {
        let (acts, workspace) = try await acts()
        let version = workspace.version
        writer.failure = failure

        await #expect(throws: failure) {
            try await acts.save(CareFields(.loans, today: .today(), currency: "EUR"), over: nil, of: "1")
        }
        #expect(workspace.version == version + 1)

        writer.failure = .network
        await #expect(throws: Failure.network) {
            try await acts.save(CareFields(.loans, today: .today(), currency: "EUR"), over: nil, of: "1")
        }
        #expect(workspace.version == version + 1)
    }

    @Test
    func anItemThatIsBackAlreadyIsNoFailure() async throws {
        let (acts, workspace) = try await acts()
        let version = workspace.version
        writer.failure = .conflict

        for kind in [CareKind.loans, .services] {
            let finish = CareFinish(try .sample(kind), today: .today(), currency: "EUR")
            try await acts.finish(finish, of: "1")
        }

        #expect(writer.calls == ["finish r1 of 1", "finish r1 of 1"])
        #expect(workspace.version == version + 2)
    }

    /// The cost would be lost without a word.
    @Test
    func aCostThatTheServerDoesNotTakeIsTold() async throws {
        let (acts, _) = try await acts()
        writer.failure = .conflict
        var finish = CareFinish(try .sample(.services), today: .today(), currency: "EUR")
        finish.fields.cost = "120"

        await #expect(throws: Failure.conflict) { try await acts.finish(finish, of: "1") }
    }

    @Test
    func aRecordThatIsGoneAlreadyIsDeleted() async throws {
        let (acts, workspace) = try await acts()
        let version = workspace.version
        writer.failure = .missing

        acts.delete(try .sample(.reminders), of: "1")
        await settle(acts.removal)

        #expect(writer.calls == ["delete r1 of 1"])
        #expect(workspace.version == version + 1)
        #expect(banners.current == nil)
    }

    @Test
    func aDeletionThatFailsIsTold() async throws {
        let (acts, workspace) = try await acts()
        let version = workspace.version
        writer.failure = .network

        acts.delete(try .sample(.reminders), of: "1")
        await settle(acts.removal)

        #expect(banners.current?.text.key == Failure.network.text.key)
        #expect(workspace.version == version)
    }

    // MARK: - Why an item gets no form

    @Test
    func severalPiecesAreRefusedForWhatTheServerTracksByPiece() {
        for kind in [CareKind.loans, .services, .maintenance] {
            #expect(NewCareSheet.Obstacle(kind, pieces: 2, records: []) == .pieces(2))
            #expect(NewCareSheet.Obstacle(kind, pieces: 1, records: []) == nil)
        }
        for kind in [CareKind.reminders, .supplies] {
            #expect(NewCareSheet.Obstacle(kind, pieces: 2, records: []) == nil)
        }
    }

    @Test
    func anItemThatIsAwayCannotGoAwayAgain() throws {
        let service = try CareRecord.sample(.services)
        let ended = try CareRecord.sample(.loans, ["returned_at": "2026-12-01"])

        for kind in [CareKind.loans, .services] {
            #expect(NewCareSheet.Obstacle(kind, pieces: 1, records: [ended, service]) == .absence(service))
            #expect(NewCareSheet.Obstacle(kind, pieces: 1, records: [ended]) == nil)
        }
        #expect(NewCareSheet.Obstacle(.maintenance, pieces: 1, records: [service]) == nil)
    }

    private func settle(_ submission: Submission) async {
        while submission.isBusy { await Task.yield() }
    }
}

extension CareRecord {
    static func sample(_ kind: CareKind, _ row: JSONObject = [:], id: String = "r1") throws -> CareRecord {
        var row = row
        row["id"] = .text(id)
        return try CareRecord(kind, .object(row))
    }
}

/// Writes down what the app changes in the records.
nonisolated private final class StubCareWriter: CareWriting {
    private struct State {
        var calls: [String] = []
        var failure: Failure?
    }

    private let state = Mutex(State())

    var calls: [String] { state.withLock { $0.calls } }
    var failure: Failure? {
        get { state.withLock { $0.failure } }
        set { state.withLock { $0.failure = newValue } }
    }

    private func note(_ call: String) throws {
        try state.withLock {
            $0.calls.append(call)
            if let failure = $0.failure { throw failure }
        }
    }

    func add(_ fields: CareFields, toItem item: Item.ID, in inventory: Inventory) async throws {
        try note("add \(fields.kind.rawValue) to \(item)")
    }

    func change(
        _ record: CareRecord, to fields: CareFields, ofItem item: Item.ID, in inventory: Inventory
    ) async throws {
        try note("change \(record.id) of \(item)")
    }

    func delete(_ record: CareRecord, ofItem item: Item.ID, in inventory: Inventory) async throws {
        try note("delete \(record.id) of \(item)")
    }

    func finish(_ finish: CareFinish, ofItem item: Item.ID, in inventory: Inventory) async throws {
        try note("finish \(finish.record.id) of \(item)")
    }
}
