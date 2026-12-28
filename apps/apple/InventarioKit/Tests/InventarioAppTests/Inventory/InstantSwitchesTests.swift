import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(5)))
struct InstantSwitchesTests {
    /// What the server has, and what it was asked for.
    private final class Server {
        var isOn = ["a": true, "b": true]
        var requests: [String] = []
        var failure: Failure?
        var beforeAnswer: (() async -> Void)?

        func save(_ id: String) -> (Bool) async throws -> Void {
            { [self] isOn in
                requests.append("\(id) \(isOn)")
                let (failure, wait) = (failure, beforeAnswer)
                beforeAnswer = nil
                await wait?()
                if let failure { throw failure }
                self.isOn[id] = isOn
            }
        }
    }

    private let server = Server()
    private let switches = InstantSwitches<String>()

    private func turn(_ id: String, _ isOn: Bool) { switches.turn(id, on: isOn, save: server.save(id)) }
    private func isOn(_ id: String) -> Bool { switches.isOn(id, saved: server.isOn[id] ?? false) }

    @Test
    func aSwitchMovesBeforeTheServerAnswers() async throws {
        let hold = Hold()
        server.beforeAnswer = hold.wait

        turn("a", false)
        try await wait { server.requests == ["a false"] }
        #expect(!isOn("a"))
        #expect(server.isOn["a"] == true)
        #expect(!switches.isSettled)

        hold.end()
        try await wait { switches.isSettled }
        #expect(server.isOn["a"] == false)
        #expect(!isOn("a"))
        #expect(switches.refusal == nil)
    }

    @Test
    func aSwitchThatIsNotSavedGoesBackWithTheReason() async throws {
        server.failure = .network

        turn("a", false)
        #expect(!isOn("a"))
        try await wait { switches.refusal != nil }

        #expect(isOn("a"))
        #expect(switches.refusal?.id == "a")
        #expect(switches.refusal?.failure == .network)

        server.failure = nil
        turn("b", false)
        #expect(switches.refusal == nil)
    }

    /// The list of the hidden sections has all of them, so the second request begins with the answer to the first one.
    @Test
    func theRequestsWaitForEachOther() async throws {
        let hold = Hold()
        server.beforeAnswer = hold.wait
        turn("a", false)
        try await wait { !server.requests.isEmpty }

        turn("b", false)
        for _ in 0..<20 { await Task.yield() }
        #expect(server.requests == ["a false"])
        #expect(!isOn("b"))

        hold.end()
        try await wait { server.isOn == ["a": false, "b": false] }
        #expect(server.requests == ["a false", "b false"])
    }

    /// A refusal of the first request says nothing about what the person wants now.
    @Test(arguments: [nil, Failure.server])
    func theLastPositionCounts(failure: Failure?) async throws {
        let hold = Hold()
        server.beforeAnswer = hold.wait
        server.failure = failure
        turn("a", false)
        try await wait { !server.requests.isEmpty }
        server.failure = nil

        turn("a", true)
        turn("a", false)
        hold.end()
        try await wait { server.requests.count == 2 && server.isOn["a"] == false }

        #expect(server.requests == ["a false", "a false"])
        #expect(!isOn("a"))
        #expect(switches.refusal == nil)
    }

    @Test
    func somebodyWhoHasLeftThePageIsTold() async throws {
        var told: [Failure] = []
        switches.tellElsewhere = { told.append($0) }
        server.failure = .server

        turn("a", false)
        try await wait { !told.isEmpty }

        #expect(told == [.server])
    }
}
