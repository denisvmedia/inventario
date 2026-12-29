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

    /// How many requests for the providers have begun, and how many are under way.
    private(set) var questions = (begun: 0, underWay: 0)
    let providers = Later<[SignInProvider]>()
    var onAnswer: (() throws -> Void)?
    let login = Later<Result<SignInResult, Failure>>()
    private(set) var visit = Visit.none

    func offer() async throws -> [SignInProvider] {
        questions = (questions.begun + 1, questions.underWay + 1)
        defer { questions.underWay -= 1 }
        let answer = try await providers.value()
        defer { onAnswer = nil }
        try onAnswer?()
        return answer
    }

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

enum SignInField { case email, password }

@MainActor
@Observable
private final class SignInPage {
    var isThere = true
    /// What the sign-in is told about the server screen.
    var isCovered = false
    var hasCover = false
    /// A window of its own has the phase of an app in the background.
    var phase = ScenePhase.active
    /// The one that the screen uses.
    @ObservationIgnored weak var model: SignInModel?
}

private struct SignInSample: View {
    @Bindable var page: SignInPage
    let screen: () -> SignInScreen<EmptyView>

    var body: some View {
        if page.isThere {
            screen()
                .environment(\.isCovered, page.isCovered)
                .environment(\.scenePhase, page.phase)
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
                try await server.offer()
            })
        }

        private func provider() throws -> SignInProvider {
            try #require(SignInProvider(name: "google", label: "Sample ID"))
        }

        /// An answer opens the keyboard in the time of `patience`, which is long, because the Mac can be slow.
        private func show(
            patience: Duration = .seconds(600), offersAccounts: Bool = true
        ) async throws -> HostedWindow {
            let client = AppClient(device: .iPhone)
            let connections = Connections(plane: .inventory, client: client, store: MemorySessionStore())
            try await connections.select(try Endpoint("home.example"))
            let active = try #require(await connections.active)
            // SwiftUI keeps the first model only.
            return try HostedWindow(SignInSample(page: page) { [page, server, offer] in
                let model = SignInModel(server)
                page.model = page.model ?? model
                return SignInScreen(
                    active, offersAccounts: offersAccounts, model: model, offer: offer, patience: patience
                )
            })
        }

        private func text(in field: SignInField) -> String? {
            field == .email ? page.model?.email : page.model?.password
        }

        /// A moment in which something wrong would happen.
        private func pause() async throws { try await Task.sleep(for: .milliseconds(700)) }

        /// The form for a new account hands over the email. The server may not have named its providers by then.
        @Test
        func anEmailOpensTheKeyboardForThePasswordBeforeTheProvidersAreKnown() async throws {
            page.isCovered = true
            let window = try await show()
            defer { window.close() }
            try await wait { window.fields.count == 2 && server.questions.underWay == 1 }

            page.model?.email = "person@example.org"
            page.isCovered = false
            try await wait { window.fields.last?.isFirstResponder == true }
            #expect(offer.providers == nil)
        }

        /// Nobody asks a provider about an operator, so there is no answer to wait for.
        @Test
        func theKeyboardOfAnOperatorOpensAtOnce() async throws {
            let window = try await show(patience: .zero, offersAccounts: false)
            defer { window.close() }

            try await wait { window.fields.first?.isFirstResponder == true }
            #expect(offer.providers == nil)
        }

        /// If nothing is `typed`, the tap and answer arrive in the same main actor turn, before SwiftUI sees either.
        /// Yielding to the server and racing the screen to the keyboard can miss that moment on a busy simulator.
        @Test(arguments: [(SignInField.email, ""), (.email, "person"), (.password, "")], [false, true])
        func aLateAnswerLeavesTheKeyboardWhereItIs(
            tapped: (field: SignInField, typed: String), hasProvider: Bool
        ) async throws {
            let providers = hasProvider ? [try provider()] : []
            let window = try await show()
            defer { window.close() }
            try await wait { window.fields.count == 2 && server.questions.underWay == 1 }
            let field = try #require(tapped.field == .email ? window.fields.first : window.fields.last)
            if tapped.typed.isEmpty {
                try await wait { window.window.isKeyWindow && field.window === window.window }
                server.onAnswer = {
                    try #require(field.becomeFirstResponder())
                    #expect(window.focused === field)
                }
                server.providers.come(providers)
                try await wait { offer.providers != nil }
            } else {
                try await wait { field.becomeFirstResponder() }
                field.insertText(tapped.typed)
                try await wait { text(in: tapped.field) == tapped.typed }
                server.providers.come(providers)
                try await wait { offer.providers != nil }
            }
            #expect(offer.providers == providers)
            try await pause()

            try #require(window.focused === field)
            field.insertText("@example.org")
            try await wait { text(in: tapped.field) == tapped.typed + "@example.org" }
        }

        @Test(arguments: [true, false])
        func onlyAnEarlyAnswerOpensTheKeyboard(isEarly: Bool) async throws {
            let window = try await show(patience: isEarly ? .seconds(600) : .zero)
            defer { window.close() }
            try await wait { server.questions.underWay == 1 }

            server.providers.come([])
            try await wait { offer.providers != nil }
            if isEarly { try await wait { window.focused != nil } }
            try await pause()

            #expect((window.focused != nil) == isEarly)
        }

        /// Until the server screen is gone, its field can have the keyboard.
        @Test
        func aFieldOfAnotherPageDoesNotKeepTheKeyboardClosed() async throws {
            let old = try HostedWindow(TextField(text: .constant("")) { Text(verbatim: "Old") }.focusMark("old"))
            defer { old.close() }
            try await wait { old.fields.first?.becomeFirstResponder() == true }
            let window = try await show()
            defer { window.close() }
            try await wait { server.questions.underWay == 1 }
            try #require(UIApplication.shared.keyboardMarks.contains { $0.id == AnyHashable("old") })

            server.providers.come([])
            try await wait { window.focused != nil }
        }

        /// The system ends a request some time after the app has left the screen, and that is no answer.
        @Test
        func theQuestionForTheProvidersStopsInTheBackground() async throws {
            let window = try await show()
            defer { window.close() }
            try await wait { server.questions == (1, 1) }

            page.phase = .background
            try await wait { server.questions == (1, 0) }
            try await pause()
            #expect(server.questions == (1, 0))
            #expect(offer.providers == nil)

            page.phase = .active
            try await wait { server.questions.begun > 1 }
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
