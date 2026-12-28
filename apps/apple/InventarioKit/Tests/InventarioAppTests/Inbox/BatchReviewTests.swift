import Foundation
import Synchronization
import Testing

@testable import InventarioApp
@testable import InventarioCore

/// The page with what the server has found on scanned files.
@Suite(.timeLimit(.minutes(5)))
struct BatchReviewTests {
    private let service = StubReviews()

    private func page(_ clock: any Clock<Duration> = HastyClock()) async throws -> (BatchReview, Workspace) {
        let workspace = try await Workspace.sample()
        return (BatchReview("s1", in: workspace, service: service, clock: clock), workspace)
    }

    private func candidate(_ id: String, on page: BatchReview) throws -> ScanReview.Candidate {
        try #require(page.review?.candidates.first { $0.id == id })
    }

    private func chosen(_ page: BatchReview) -> [String] {
        page.review?.candidates.filter(page.isChosen).map(\.id) ?? []
    }

    // MARK: - Waiting for the server

    @Test
    func thePageLooksAgainWhileTheServerWorks() async throws {
        let clock = NotingClock()
        let (page, _) = try await page(clock)
        service.change { $0.looksUntilDone = 3 }

        await page.follow()

        #expect(service.now.reads == 4)
        #expect(clock.noted == Array(repeating: .milliseconds(2500), count: 3))
        #expect(page.review?.isProcessing == false)
        #expect(chosen(page) == ["a"])
    }

    @Test
    func theWaitingEndsWithThePage() async throws {
        let clock = PatientClock()
        let (page, _) = try await page(clock)
        service.change { $0.looksUntilDone = .max }
        let visit = Task { await page.follow() }
        try await wait { clock.underWay == 1 }

        visit.cancel()
        await visit.value

        #expect(clock.underWay == 0)
        #expect(service.now.reads == 1)
    }

    @Test
    func aLostLookIsRepeatedAndAGoneReviewIsNot() async throws {
        let (page, _) = try await page()
        service.change { ($0.looksUntilDone, $0.failures) = (2, [2: .network]) }
        await page.follow()
        #expect(page.failure == nil)
        #expect(page.review?.isProcessing == false)

        service.change { ($0.looksUntilDone, $0.failures) = (.max, [$0.reads + 2: .missing]) }
        await page.follow()
        #expect(page.failure == .missing)
    }

    @Test
    func aFailureOfTheFirstLookWaitsForThePerson() async throws {
        let (page, workspace) = try await page()
        service.change { $0.failures = [1: .network] }

        await page.follow()

        #expect(page.failure == .network)
        #expect(page.review == nil)
        #expect(service.now.reads == 1)
        #expect(workspace.isWaitingForNetwork)
    }

    // MARK: - The choice

    @Test
    func aSwitchMovesAtOnceAndThePageShowsWhatOthersHaveDone() async throws {
        let (page, _) = try await page()
        await page.follow()
        let hold = service.holdNextChoice()

        page.choose(try candidate("b", on: page), true)
        #expect(chosen(page) == ["a", "b"])
        try await wait { service.now.choices == ["b true"] }
        #expect(service.now.chosen == ["a"])

        // Somebody else changes the other one.
        service.change { $0.chosen = [] }
        hold.end()
        try await wait { chosen(page) == ["b"] }
        #expect(page.problem == nil)
    }

    /// The answer to an earlier look has the old choice.
    @Test
    func aLateLookDoesNotTurnASwitchBack() async throws {
        let (page, _) = try await page()
        await page.follow()
        let hold = service.holdNextRead()
        let late = Task { await page.load() }
        try await wait { service.now.reads == 2 }

        page.choose(try candidate("a", on: page), false)
        try await wait { page.switches.isSettled }
        hold.end()
        await late.value

        #expect(chosen(page) == [])
    }

    @Test
    func aSwitchThatCannotBeSavedGoesBack() async throws {
        let (page, _) = try await page()
        await page.follow()
        service.change { $0.choiceFailure = .network }

        page.choose(try candidate("b", on: page), true)
        try await wait { page.switches.refusal != nil }

        #expect(chosen(page) == ["a"])
        #expect(page.problem == nil)
    }

    /// Somebody has made a draft of it in the meantime.
    @Test
    func aChoiceThatComesTooLateShowsTheReviewOfNow() async throws {
        let (page, _) = try await page()
        await page.follow()
        service.change { ($0.choiceFailure, $0.drafts) = (.conflict, ["b"]) }

        page.choose(try candidate("b", on: page), true)
        try await wait { page.switches.isSettled }

        #expect(page.problem == .batchChanged)
        #expect(page.switches.refusal == nil)
        #expect(try candidate("b", on: page).draft == "draft-b")

        page.choose(try candidate("a", on: page), false)
        #expect(page.problem == nil)
    }

    // MARK: - The drafts

    @Test
    func theDraftsAreMadeFromWhatIsOnTheScreen() async throws {
        let (page, workspace) = try await page()
        await page.follow()
        let hold = service.holdNextChoice()
        page.choose(try candidate("b", on: page), true)
        var isDone = false

        page.createDrafts { isDone = true } onFailure: { _ in }
        #expect(page.creation.isBusy)
        // The last choice is still on its way.
        try await wait { service.now.choices.count == 1 }
        #expect(service.now.created.isEmpty)
        hold.end()
        try await wait { !page.creation.isBusy }

        #expect(service.now.created == [["a", "b"]])
        #expect(isDone)
        #expect(workspace.version == 1)
    }

    @Test
    func aChangedReviewIsReportedAndLoadedAgain() async throws {
        let (page, workspace) = try await page()
        await page.follow()
        service.change { $0.creationFailure = .batchChanged }
        var failures: [Failure] = []

        page.createDrafts { Issue.record("Nothing is done") } onFailure: { failures.append($0) }
        try await wait { !page.creation.isBusy }

        #expect(page.problem == .batchChanged)
        #expect(failures == [.batchChanged])
        // The page and the badge follow the version.
        #expect(workspace.version == 1)
    }

    @Test
    func aDraftThatCouldNotBeMadeKeepsThePage() async throws {
        let (page, workspace) = try await page()
        await page.follow()
        service.change { $0.broken = ["a"] }

        page.createDrafts { Issue.record("Something is missing") } onFailure: { _ in }
        try await wait { !page.creation.isBusy }

        #expect(page.review?.hasFailedDrafts == true)
        #expect(page.problem == nil)
        #expect(page.hasChoice)
        #expect(workspace.version == 1)
    }
}

/// A server with one review of the candidates a and b. The first one is chosen.
nonisolated private final class StubReviews: ScanReviewService {
    struct State {
        /// How many looks find the server at work.
        var looksUntilDone = 0
        var chosen: Set<String> = ["a"]
        var drafts: Set<String> = []
        /// Those that cannot become a draft.
        var broken: Set<String> = []
        var hasTried = false
        /// By the number of the look.
        var failures: [Int: Failure] = [:]
        var choiceFailure: Failure?
        var creationFailure: Failure?

        var reads = 0
        var choices: [String] = []
        /// What was chosen on the screen at each request for drafts.
        var created: [[String]] = []

        var beforeRead: (@Sendable () async -> Void)?
        var beforeChoice: (@Sendable () async -> Void)?

        func candidate(_ id: String) -> JSONValue {
            [
                "id": .text(id), "fields": ["name": ["value": .text("Thing \(id)")]],
                "selected": .flag(chosen.contains(id)), "draft_id": drafts.contains(id) ? .text("draft-\(id)") : nil,
                "outcome": hasTried && broken.contains(id) ? "failed" : "pending"
            ]
        }

        func review() throws -> ScanReview {
            try ScanReview([
                "data": [
                    "id": "s1",
                    "attributes": [
                        "state": .text(looksUntilDone > 0 ? "processing" : "review"),
                        "candidates": .list(["a", "b"].map(candidate)), "sources": []
                    ]
                ]
            ])
        }
    }

    private let state = Mutex(State())
    var now: State { state.withLock { $0 } }

    func change(_ body: (inout State) -> Void) { state.withLock { body(&$0) } }

    /// The next answer is made at once and waits until the test ends the hold.
    func holdNextRead() -> Hold {
        let hold = Hold()
        change { [wait = hold.wait] in $0.beforeRead = wait }
        return hold
    }

    /// The next choice reaches the server when the test ends the hold.
    func holdNextChoice() -> Hold {
        let hold = Hold()
        change { [wait = hold.wait] in $0.beforeChoice = wait }
        return hold
    }

    func review(_ id: ScanReview.ID, in inventory: Inventory) async throws -> ScanReview {
        let (now, wait) = state.withLock { state in
            state.reads += 1
            defer {
                state.beforeRead = nil
                state.looksUntilDone = max(0, state.looksUntilDone - 1)
            }
            return (state, state.beforeRead)
        }
        await wait?()
        if let failure = now.failures[now.reads] { throw failure }
        return try now.review()
    }

    func choose(
        _ candidate: ScanReview.Candidate.ID, _ isChosen: Bool, in review: ScanReview.ID, of inventory: Inventory
    ) async throws -> ScanReview.Candidate {
        let wait = state.withLock { state in
            state.choices.append("\(candidate) \(isChosen)")
            defer { state.beforeChoice = nil }
            return state.beforeChoice
        }
        await wait?()
        return try state.withLock { state in
            if let failure = state.choiceFailure { throw failure }
            if isChosen { state.chosen.insert(candidate) } else { state.chosen.remove(candidate) }
            return ScanReview.Candidate(state.candidate(candidate), id: candidate)
        }
    }

    func createDrafts(from shown: ScanReview, in inventory: Inventory) async throws -> ScanReview {
        try state.withLock { state in
            if let failure = state.creationFailure { throw failure }
            state.created.append(shown.open.filter(\.isChosen).map(\.id))
            state.hasTried = true
            state.drafts.formUnion(state.chosen.subtracting(state.broken))
            return try state.review()
        }
    }
}
