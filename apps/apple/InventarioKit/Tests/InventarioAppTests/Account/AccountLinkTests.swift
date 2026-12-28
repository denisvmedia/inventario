import Foundation
import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(5)))
struct AccountLinkTests {
    @Test
    func aFailedRefreshCannotOfferAnActionThatHasAlreadySucceeded() async throws {
        let workspace = try await Workspace.sample()
        let rows = PageLoader<String> { throw Failure.network }
        rows.take("Connect")
        rows.invalidate()
        await rows.load(in: workspace)
        #expect(rows.value == nil)
        #expect(rows.failure == .network)
        #expect(workspace.isWaitingForNetwork)
    }

    @Test
    func onlyProviderDiscoveryIsOffline() async throws {
        let workspace = try await Workspace.sample()
        let accounts = PageLoader<ConnectedAccounts> { throw Failure.network }
        let status = PageLoader<TwoStepStatus> { .off }
        let version = workspace.version
        await accounts.load(in: workspace)
        await status.load(in: workspace)
        #expect(accounts.failure == .network)
        #expect(status.failure == nil)
        workspace.serverMayBeInReach()
        #expect(workspace.version == version + 1)
    }

    @Test
    func aSecondTapKeepsTheVisitAndLeavingForgetsItsResult() async throws {
        let model = AccountLink()
        let provider = try #require(SignInProvider(name: "oidc", label: "Sample ID"))
        let (events, continuation) = AsyncStream.makeStream(of: Void.self)
        var calls = 0
        var results = 0
        let visit: AccountLink.Link = { _, finishing in
            calls += 1
            for await _ in events { break }
            try finishing()
        }
        model.start(provider, link: visit) { _ in results += 1 }
        model.start(provider, link: visit) { _ in results += 1 }
        while calls == 0 { await Task.yield() }
        #expect(calls == 1)
        model.leave()
        continuation.finish()
        model.start(provider) { _, finishing in
            try finishing()
            model.cancel()
            #expect(model.step == .finishing)
        } done: { _ in results += 1 }
        while model.step != nil { await Task.yield() }
        #expect(results == 1)
        #expect(model.failure == nil)
    }

    @Test
    func cancellationOnlyAppliesToTheOpenPage() throws {
        let model = AccountLink()
        let provider = try #require(SignInProvider(name: "oidc", label: "Sample ID"))
        model.start(provider) { _, _ in Issue.record("The visit was canceled") } done: { _ in
            Issue.record("The canceled visit returned")
        }
        model.cancel()
        #expect(model.failure == .ssoCanceled)
        model.leave()
        #expect(model.failure == nil)
    }
}
