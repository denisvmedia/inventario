import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(1)))
struct ServerModelTests {
    /// A server that the model asks. Each check takes the next answer, and the last one stays.
    private final class Servers {
        var answers: [Failure?] = [nil]
        var checked: [Endpoint] = []
        var selected: [Endpoint] = []
        var selectFailure: Failure?
        var onCheck: () async throws -> Void = {}

        func check(_ endpoint: Endpoint) async throws {
            checked.append(endpoint)
            try await onCheck()
            if let failure = answers.count > 1 ? answers.removeFirst() : answers[0] { throw failure }
        }

        func select(_ endpoint: Endpoint) async throws {
            if let selectFailure { throw selectFailure }
            selected.append(endpoint)
        }

        func model(current: Endpoint? = nil, presence: Presence = Presence(clock: HastyClock())) -> ServerModel {
            ServerModel(current: current, presence: presence, check: check, select: select)
        }
    }

    private let servers = Servers()
    private let home = try? Endpoint("home.example")
    private let other = try? Endpoint("other.example")

    @Test
    func anAddressIsCheckedAndThenUsed() async throws {
        let model = servers.model()
        #expect(!model.canConnect)

        model.address = "home.example"
        model.connect()
        #expect(model.phase == .checking)
        await model.work?.value

        #expect(model.phase == .done)
        #expect(servers.checked == [try #require(home)])
        #expect(servers.selected == servers.checked)
    }

    @Test
    func aMalformedAddressNeedsNoRequest() {
        let model = servers.model()
        model.address = "home.example/?query"

        model.connect()

        #expect(model.failure == .invalidAddress)
        #expect(model.phase == .editing)
        #expect(servers.checked.isEmpty)
    }

    @Test
    func aFailureStaysUntilAnEdit() async {
        servers.answers = [.certificate]
        let model = servers.model()
        model.address = "home.example"
        model.connect()
        await model.work?.value
        #expect(model.failure == .certificate)
        #expect(model.canConnect)

        model.address = "home.exampl"

        #expect(model.failure == nil)
        #expect(servers.selected.isEmpty)
    }

    @Test
    func anEditEndsTheCheck() async {
        servers.onCheck = { try await Task.sleep(for: .seconds(60)) }
        let model = servers.model()
        model.address = "home.example"
        model.connect()
        let check = model.work

        model.address = "other.example"
        await check?.value

        #expect(model.phase == .editing)
        #expect(model.failure == nil)
        #expect(servers.selected.isEmpty)
    }

    /// The answer is there already when the person edits the address.
    @Test
    func anEditEndsACheckThatHasItsAnswer() async throws {
        for current in [nil, try #require(other)] {
            let model = servers.model(current: current)
            servers.onCheck = { model.address = "third.example" }
            model.address = "home.example"

            model.connect()
            await model.work?.value

            #expect(model.phase == .editing)
            #expect(servers.selected.isEmpty)
        }
    }

    @Test
    func onlyOneCheckRunsAtATime() async {
        let model = servers.model()
        model.address = "home.example"

        model.connect()
        model.connect()
        await model.work?.value

        #expect(servers.checked.count == 1)
    }

    @Test
    func anotherServerNeedsAConfirmation() async throws {
        let model = servers.model(current: home)
        #expect(model.address == "home.example")
        model.address = "other.example"
        model.connect()
        await model.work?.value
        #expect(model.phase == .confirming(try #require(other)))
        #expect(servers.selected.isEmpty)

        model.cancel()
        #expect(model.phase == .editing)
        model.confirm()
        #expect(servers.selected.isEmpty)

        model.connect()
        await model.work?.value
        model.confirm()
        await model.work?.value

        #expect(model.phase == .done)
        #expect(servers.selected == [try #require(other)])
    }

    @Test
    func theSameServerNeedsNone() async {
        let model = servers.model(current: home)
        model.address = "https://home.example/"

        model.connect()
        await model.work?.value

        #expect(model.phase == .done)
    }

    @Test
    func nothingStopsTheChangeOnceItIsConfirmed() async {
        let model = servers.model(current: home)
        model.address = "other.example"
        model.connect()
        await model.work?.value

        model.confirm()
        #expect(model.phase == .switching)
        model.cancel()
        await model.work?.value

        #expect(model.phase == .done)
        #expect(servers.selected.count == 1)
    }

    @Test
    func aServerThatCannotBeStoredIsAFailure() async {
        servers.selectFailure = .storage
        let model = servers.model()
        model.address = "home.example"

        model.connect()
        await model.work?.value

        #expect(model.failure == .storage)
        #expect(model.phase == .editing)
    }

    // MARK: The question about the local network

    @Test(arguments: [Failure.localNetworkDenied, .network])
    func aCheckIsRepeatedAfterAQuestionOfTheSystem(failure: Failure) async {
        servers.answers = [failure, nil]
        let presence = Presence(clock: PatientClock())
        let model = servers.model(presence: presence)
        model.address = "home.example"
        model.connect()
        while servers.checked.isEmpty { await Task.yield() }

        presence.isActive = false
        for _ in 0..<20 { await Task.yield() }
        #expect(model.phase == .checking)
        #expect(servers.checked.count == 1)
        presence.isActive = true
        await model.work?.value

        #expect(model.phase == .done)
        #expect(servers.checked.count == 2)
    }

    @Test
    func aQuestionDuringTheRequestCountsToo() async {
        servers.answers = [.network, nil]
        let presence = Presence(clock: HastyClock())
        servers.onCheck = {
            presence.isActive = false
            presence.isActive = true
        }
        let model = servers.model(presence: presence)
        model.address = "home.example"

        model.connect()
        await model.work?.value

        #expect(servers.checked.count == 2)
        #expect(model.phase == .done)
    }

    @Test
    func aRefusalIsShownAfterTheSecondCheck() async {
        servers.answers = [.localNetworkDenied]
        let presence = Presence(clock: HastyClock())
        servers.onCheck = {
            presence.isActive = false
            presence.isActive = true
        }
        let model = servers.model(presence: presence)
        model.address = "home.example"

        model.connect()
        await model.work?.value

        #expect(servers.checked.count == 2)
        #expect(model.failure == .localNetworkDenied)
    }

    @Test
    func aRefusedCheckGoesOnOnceItIsAllowed() async {
        servers.answers = [.localNetworkDenied]
        let model = servers.model()
        model.address = "home.example"
        model.connect()
        await model.work?.value
        #expect(model.failure == .localNetworkDenied)

        servers.answers = [.localNetworkDenied, .localNetworkDenied, nil]
        await model.waitForPermission()
        await model.work?.value

        #expect(model.phase == .done)
        #expect(servers.checked.count == 5)
    }

    @Test
    func anAllowedCheckShowsWhatElseIsWrong() async {
        servers.answers = [.localNetworkDenied, .certificate]
        let model = servers.model()
        model.address = "home.example"
        model.connect()
        await model.work?.value

        await model.waitForPermission()
        await model.work?.value

        #expect(model.failure == .certificate)
        await model.waitForPermission()
        #expect(servers.checked.count == 3)
    }

    @Test
    func anEditEndsTheWaitForPermission() async {
        servers.answers = [.localNetworkDenied]
        let model = servers.model()
        model.address = "home.example"
        model.connect()
        await model.work?.value

        servers.onCheck = { model.address = "other.example" }
        await model.waitForPermission()

        #expect(model.failure == nil)
        #expect(model.phase == .editing)
        #expect(servers.checked.count == 2)
    }

    @Test
    func aCanceledCheckDoesNotWaitForTheAnswer() async {
        servers.answers = [.network]
        let model = servers.model(presence: Presence(clock: PatientClock()))
        model.address = "home.example"
        model.connect()
        while servers.checked.isEmpty { await Task.yield() }

        model.cancel()
        await model.work?.value

        #expect(model.failure == nil)
        #expect(servers.checked.count == 1)
    }
}
