import InventarioCore
import Observation

/// What the review of scanned files asks the server for.
protocol ScanReviewService: Sendable {
    func review(_ id: ScanReview.ID, in inventory: Inventory) async throws -> ScanReview
    func choose(
        _ candidate: ScanReview.Candidate.ID, _ isChosen: Bool, in review: ScanReview.ID, of inventory: Inventory
    ) async throws -> ScanReview.Candidate
    func createDrafts(from shown: ScanReview, in inventory: Inventory) async throws -> ScanReview
}

extension Connection: ScanReviewService {}

/// The page with what the server has found on scanned files. The other members see the same review and can change it.
@Observable
final class BatchReview {
    /// How long the server gets before the next look at files that it still reads.
    static let pause = Duration.milliseconds(2500)

    /// What the server has said last. Nil before the first answer.
    private(set) var review: ScanReview?
    /// Why the review could not be loaded.
    private(set) var failure: Failure?
    /// Whether a choice of the person came too late, because somebody else has changed the review.
    private(set) var isOverruled = false
    let creation = Submission()
    /// Where the person has put the switches that the server does not have yet.
    let switches = InstantSwitches<ScanReview.Candidate.ID>()

    @ObservationIgnored private let id: ScanReview.ID
    @ObservationIgnored private let workspace: Workspace
    @ObservationIgnored private let service: any ScanReviewService
    @ObservationIgnored private let clock: any Clock<Duration>
    /// Counts the loads. An answer that a later one or a change has overtaken could lack what the person has done.
    @ObservationIgnored private var number = 0

    init(
        _ id: ScanReview.ID, in workspace: Workspace, service: (any ScanReviewService)? = nil,
        clock: any Clock<Duration> = ContinuousClock()
    ) {
        self.id = id
        self.workspace = workspace
        self.service = service ?? workspace.connection
        self.clock = clock
    }

    // MARK: - Loading

    /// Loads the review, and again and again while the server reads the files. The page runs this as long as it is on
    /// the screen, and its end is also the end of a request that is under way.
    func follow() async {
        await load()
        while review?.isProcessing == true, failure.map(Self.passing.contains) ?? true {
            guard (try? await clock.sleep(for: Self.pause)) != nil else { return }
            await load()
        }
    }

    /// The failures that can be over at the next look.
    private static let passing: Set<Failure> = [.network, .server]

    func load() async {
        number += 1
        let own = number
        do {
            let new = try await service.review(id, in: workspace.inventory)
            if own == number { (review, failure) = (new, nil) }
        } catch {
            guard own == number, let failure = error as? Failure else { return }
            self.failure = failure
            workspace.missed(failure)
        }
    }

    // MARK: - The choice

    func isChosen(_ candidate: ScanReview.Candidate) -> Bool {
        switches.isOn(candidate.id, saved: candidate.isChosen)
    }

    /// Whether something would become a draft.
    var hasChoice: Bool { review?.open.contains(where: isChosen) == true }

    /// The switch moves at once. Then the server gets the choice, and the page shows what the others have done.
    func choose(_ candidate: ScanReview.Candidate, _ isChosen: Bool) {
        isOverruled = false
        creation.reset()
        switches.turn(candidate.id, on: isChosen) { [self] isChosen in
            do {
                take(try await service.choose(candidate.id, isChosen, in: id, of: workspace.inventory))
            } catch let failure as Failure where failure == .conflict || failure == .missing {
                // It has become a draft, or the server has read its file once more.
                isOverruled = true
                await load()
                throw CancellationError()
            }
            Task { await load() }
        }
    }

    private func take(_ candidate: ScanReview.Candidate) {
        number += 1
        guard let index = review?.candidates.firstIndex(where: { $0.id == candidate.id }) else { return }
        review?.candidates[index] = candidate
    }

    /// Why the last thing that the person wanted did not happen.
    var problem: Failure? { isOverruled ? .batchChanged : creation.failure }

    // MARK: - The drafts

    /// What the person sees at this moment.
    private var shown: ScanReview? {
        guard var shown = review else { return nil }
        for index in shown.candidates.indices { shown.candidates[index].isChosen = isChosen(shown.candidates[index]) }
        return shown
    }

    /// Makes drafts of what the person has chosen. `onSuccess` is for a review that is done. When some of the drafts
    /// could not be made, the page stays.
    func createDrafts(onSuccess: @escaping () -> Void, onFailure: @escaping (Failure) -> Void) {
        guard let shown else { return }
        isOverruled = false
        creation.run { [self] in
            // The last choice can still be on its way.
            for await isSettled in Observations({ [switches] in switches.isSettled }) where isSettled { break }
            let result = try await service.createDrafts(from: shown, in: workspace.inventory)
            number += 1
            review = result
            return result
        } onSuccess: { [workspace] result in
            workspace.reload()
            if !result.hasFailedDrafts { onSuccess() }
        } onFailure: { [workspace] in
            onFailure($0)
            // The page loads again, too. It shows what the others have done. There can be drafts nevertheless.
            workspace.reload()
        }
    }
}
