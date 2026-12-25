import InventarioCore
import SwiftUI
import Testing
import UIKit

@testable import InventarioApp

/// Something that comes when the test says so.
private final class Later<Value: Sendable>: Sendable {
    private let stream: AsyncStream<Value>
    private let source: AsyncStream<Value>.Continuation

    init() { (stream, source) = AsyncStream.makeStream() }

    func come(_ value: Value) { source.yield(value) }

    func value() async throws -> Value {
        for await value in stream { return value }
        throw CancellationError()
    }
}

/// A server that takes its time.
@MainActor
private final class SlowServer: SignInService {
    enum Visit { case none, open, closed }

    let providers = Later<[SignInProvider]>()
    let login = Later<Result<SignInResult, Failure>>()
    private(set) var visit = Visit.none

    func login(email: String, password: Secret) async throws -> SignInResult { try await login.value().get() }

    func verify(_ token: Secret, code: Secret, isBackup: Bool) async throws -> SignInResult {
        throw Failure.unexpected
    }

    func authorize(
        with provider: SignInProvider, for purpose: ProviderPurpose, in web: any WebSession
    ) async throws -> ProviderGrant {
        visit = .open
        defer { visit = .closed }
        return try await Later<ProviderGrant>().value()
    }

    func signIn(with grant: ProviderGrant) async throws -> SignInResult { throw Failure.unexpected }
}

@MainActor
@Observable
private final class SignInPage {
    var isThere = true
    /// What the sign-in is told about the server screen.
    var isCovered = false
    var hasCover = false
    /// The one that the screen uses.
    @ObservationIgnored weak var model: SignInModel?
}

private struct SignInSample: View {
    @Bindable var page: SignInPage
    let screen: () -> SignInScreen

    var body: some View {
        if page.isThere {
            screen()
                .environment(\.isCovered, page.isCovered)
                // A window of its own has the phase of an app in the background.
                .environment(\.scenePhase, .active)
                .fullScreenCover(isPresented: $page.hasCover) { Text(verbatim: "Cover") }
        }
    }
}

extension FocusWishTests {
    /// Where the sign-in has the keyboard, and how long its visit to a provider lasts.
    @MainActor
    struct SignInScreenTests {
        private let page = SignInPage()
        private let server = SlowServer()
        private let offer: ProviderOffer

        init() {
            offer = ProviderOffer(networkReturns: { AsyncStream { _ in } }, request: { [server] in
                try await server.providers.value()
            })
        }

        private func provider() throws -> SignInProvider {
            try #require(SignInProvider(name: "google", label: "Sample ID"))
        }

        private func show() async throws -> HostedWindow {
            let client = AppClient(device: .iPhone)
            let connections = Connections(plane: .inventory, client: client, store: MemorySessionStore())
            try await connections.select(try Endpoint("home.example"))
            let active = try #require(await connections.active)
            // SwiftUI keeps the first model only.
            return try HostedWindow(SignInSample(page: page) { [page, server, offer] in
                let model = SignInModel(server)
                page.model = page.model ?? model
                return SignInScreen(active, offersAccounts: true, model: model, offer: offer)
            })
        }

        /// A moment in which something wrong would happen.
        private func pause() async throws { try await Task.sleep(for: .milliseconds(700)) }

        @Test(arguments: ["", "person"], [false, true])
        func aLateAnswerLeavesTheKeyboardAtTheEmail(typed: String, hasProvider: Bool) async throws {
            let window = try await show()
            defer { window.close() }
            try await wait { window.fields.first?.becomeFirstResponder() == true }
            let email = try #require(window.focused)
            email.insertText(typed)
            try await wait { page.model?.email == typed }

            server.providers.come(hasProvider ? [try provider()] : [])
            try await wait { offer.providers != nil }
            try await pause()

            #expect(window.focused === email)
            window.focused?.insertText("@example.org")
            try await wait { page.model?.email == typed + "@example.org" }
        }

        @Test(arguments: [SignInResult.needsCode(Secret("token")), nil])
        func nothingGetsTheKeyboardBehindTheServerScreen(answer: SignInResult?) async throws {
            let window = try await show()
            defer { window.close() }
            try await wait { page.model != nil }
            let model = try #require(page.model)
            (model.email, model.password) = ("person@example.org", "Password1")
            model.signIn()
            page.isCovered = true
            try await pause()

            server.login.come(answer.map { .success($0) } ?? .failure(.credentials))
            server.providers.come([])
            try await wait { !model.isBusy }
            try await pause()
            #expect(window.focused == nil)

            page.isCovered = false
            try await wait { window.focused != nil }
            #expect(window.focused?.isSecureTextEntry == !model.needsCode)
        }

        @Test
        func aVisitEndsWithItsScreenAndNotUnderACover() async throws {
            let window = try await show()
            defer { window.close() }
            try await wait { page.model != nil }
            page.model?.signIn(with: try provider(), in: ProviderSheet())
            try await wait { server.visit == .open }

            page.hasCover = true
            try await wait { window.window.rootViewController?.presentedViewController != nil }
            try await pause()
            #expect(server.visit == .open)

            page.hasCover = false
            try await pause()
            #expect(server.visit == .open)
            page.isThere = false
            try await wait { server.visit == .closed }
        }
    }
}
