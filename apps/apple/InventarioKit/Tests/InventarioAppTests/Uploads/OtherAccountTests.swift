import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct OtherAccountTests {
    private let other = DataOwner(scope: "scope", account: "other")

    @Test(arguments: [true, false])
    func theAnswerOfThePersonDecides(signsIn: Bool) async throws {
        let sample = try await SampleUploads(.network, .network)
        await sample.send()
        await sample.send()
        let asker = OtherAccount()

        let answer = Task { await asker.admits(other, sample.uploads) }
        try await wait { asker.question != nil }
        #expect(asker.question?.files == 2)
        asker.answer(signsIn)

        #expect(await answer.value == signsIn)
        #expect(asker.question == nil)
        #expect(await sample.uploads.lost(to: other) == 2, "The question itself deletes nothing")
    }

    @Test
    func nobodyIsAskedWithoutALoss() async throws {
        let sample = try await SampleUploads(.network)
        let asker = OtherAccount()
        #expect(await asker.admits(other, sample.uploads))

        await sample.send()
        #expect(await asker.admits(sample.workspace.owner, sample.uploads))
    }

    /// The sign-in has gone in the meantime, for example with a change of the server.
    @Test
    func theQuestionGoesWithTheSignIn() async throws {
        let sample = try await SampleUploads(.network)
        await sample.send()
        let asker = OtherAccount()
        let answer = Task { await asker.admits(other, sample.uploads) }
        try await wait { asker.question != nil }

        answer.cancel()

        #expect(await answer.value == false)
        #expect(asker.question == nil)
    }
}
