import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(1)))
struct SubmissionTests {
    private let submission = Submission()

    /// Waits for the request that is under way.
    private func end() async {
        while submission.isBusy { await Task.yield() }
    }

    @Test
    func theAnswerGoesToTheForm() async {
        var answers: [Int] = []

        submission.run { 7 } onSuccess: { answers.append($0) }
        #expect(submission.isBusy)
        await end()

        #expect(answers == [7])
        #expect(submission.failure == nil)
    }

    @Test
    func oneRequestRunsAtATime() async {
        var requests: [String] = []

        submission.run { requests.append("first") } onSuccess: {}
        submission.run { requests.append("second") } onSuccess: {}
        await end()

        #expect(requests == ["first"])
    }

    @Test
    func aRefusalStaysUntilAnEditOrTheNextRequest() async {
        submission.run { throw Failure.network } onSuccess: { Issue.record("There is no answer") }
        await end()
        #expect(submission.failure == .network)

        submission.reset()
        #expect(submission.failure == nil)

        submission.run { throw Failure.conflict } onSuccess: {}
        await end()
        submission.run {} onSuccess: {}
        #expect(submission.failure == nil)
        await end()
        #expect(submission.failure == nil)
    }
}
