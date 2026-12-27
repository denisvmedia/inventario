import Foundation
import InventarioCore
import Testing

@testable import InventarioApp

/// A browser whose page stays open until the test ends the visit, or the visit is canceled.
@MainActor
final class TestWeb: WebSession {
    private(set) var pages: [URL] = []
    /// Whether a visit was canceled.
    private(set) var isCanceled = false
    private var visit: AsyncStream<Result<String, Failure>>.Continuation?

    func open(_ address: URL, until scheme: String) async throws -> URL {
        let (ends, visit) = AsyncStream.makeStream(of: Result<String, Failure>.self)
        self.visit = visit
        pages.append(address)
        for await end in ends { return try #require(URL(string: try end.get())) }
        isCanceled = true
        throw CancellationError()
    }

    func opens(_ count: Int = 1) async {
        while pages.count < count { await Task.yield() }
    }

    func end(_ result: Result<String, Failure>) { visit?.yield(result) }
}

@Suite(.timeLimit(.minutes(5)))
struct ProviderSignInModelTests {
    private let web = TestWeb()
    private let grant = ProviderGrant(Secret("grant"), verifier: Secret("verifier"))

    private func provider(_ name: String) throws -> SignInProvider {
        try #require(SignInProvider.sample(name))
    }

    private func model(_ answers: Result<SignInResult, Failure>...) -> (SignInModel, TestSignInServer) {
        let server = TestSignInServer(answers)
        return (SignInModel(server), server)
    }

    @Test
    func theGrantSignsIn() async throws {
        let (model, server) = model(.success(.sample))
        model.password = "typed before"

        model.signIn(with: try provider("google"), in: web)
        #expect(model.isBusy)
        #expect(model.providerStep == .inBrowser)
        #expect(model.password.isEmpty)
        await web.opens()
        web.end(.success("grant"))
        await model.work?.value

        #expect(web.pages.map(\.path) == ["/google/signIn"])
        #expect(server.calls == [.exchange(grant)])
        #expect(model.failure == nil)
        #expect(model.providerStep == nil)
        #expect(!model.isBusy)
    }

    @Test
    func aSecondTapKeepsTheOpenAttempt() async throws {
        let (model, server) = model(.success(.sample))
        model.signIn(with: try provider("google"), in: web)
        await web.opens()

        model.signIn(with: try provider("github"), in: web)
        (model.email, model.password) = ("person@example.org", "Password1")
        model.signIn()
        web.end(.success("grant"))
        await model.work?.value

        #expect(web.pages.map(\.path) == ["/google/signIn"])
        #expect(server.calls == [.exchange(grant)])
    }

    @Test
    func theSecondStepFollowsAProvider() async throws {
        let (model, server) = model(.success(.sampleCode), .success(.sample))
        model.signIn(with: try provider("oidc"), in: web)
        await web.opens()
        web.end(.success("grant"))
        await model.work?.value

        #expect(model.needsCode)
        #expect(model.providerStep == nil)
        model.code = "123456"
        await model.work?.value

        #expect(server.calls.last == .verify(Secret("token"), Secret("123456"), false))
    }

    @Test
    func aFailedVisitSaysWhyAndLeadsToAnotherOne() async throws {
        let (model, server) = model(.success(.sample))
        model.signIn(with: try provider("google"), in: web)
        await web.opens()
        web.end(.failure(.ssoCanceled))
        await model.work?.value
        #expect(model.failure == .ssoCanceled)
        #expect(model.way == .provider)
        #expect(server.calls.isEmpty)

        model.signIn(with: try provider("google"), in: web)
        #expect(model.failure == nil)
        await web.opens(2)
        web.end(.success("grant"))
        await model.work?.value
        #expect(server.calls == [.exchange(grant)])
    }

    @Test
    func aRefusedGrantBelongsToTheProvider() async throws {
        let (model, _) = model(.failure(.ssoLinkRequired), .failure(.credentials))
        model.signIn(with: try provider("google"), in: web)
        await web.opens()
        web.end(.success("grant"))
        await model.work?.value
        #expect(model.failure == .ssoLinkRequired)
        #expect(model.way == .provider)

        (model.email, model.password) = ("person@example.org", "wrong")
        model.signIn()
        await model.work?.value
        #expect(model.failure == .credentials)
        #expect(model.way == .password)
    }

    @Test
    func cancelClosesThePageWithoutAFailure() async throws {
        let (model, server) = model()
        model.cancelProvider()
        model.signIn(with: try provider("google"), in: web)
        await web.opens()

        model.cancelProvider()
        await model.work?.value

        #expect(model.failure == nil)
        #expect(!model.isBusy)
        #expect(model.providerStep == nil)
        #expect(server.calls.isEmpty)
    }

    @Test
    func theVisitEndsWithTheModel() async throws {
        let server = TestSignInServer([])
        var model: SignInModel? = SignInModel(server)
        model?.signIn(with: try provider("google"), in: web)
        await web.opens()

        model = nil
        for _ in 0..<1000 where !web.isCanceled { await Task.yield() }

        #expect(web.isCanceled)
        #expect(server.calls.isEmpty)
    }

    /// The server takes a grant only once, so its answer must not get lost.
    @Test(arguments: [false, true])
    func nothingEndsTheExchange(endsWithTheModel: Bool) async throws {
        let (answers, answer) = AsyncStream.makeStream(of: Void.self)
        let server = TestSignInServer([.success(.sample)]) {
            for await _ in answers { break }
            try Task.checkCancellation()
        }
        var model: SignInModel? = SignInModel(server)
        model?.signIn(with: try provider("google"), in: web)
        await web.opens()
        web.end(.success("grant"))
        while !Task.isCancelled, model?.providerStep != .finishing { await Task.yield() }
        let work = model?.work

        if endsWithTheModel { model = nil } else { model?.cancelProvider() }
        answer.yield()
        await work?.value

        #expect(server.calls == [.exchange(grant)])
        #expect(model?.failure == nil)
    }
}

extension SignInProvider {
    /// A provider as a server offers it.
    static func sample(_ name: String) -> SignInProvider? {
        SignInProvider(name: name, label: "Sample ID")
    }
}
