import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(1)))
struct PageLoaderTests {
    private let server = StubAccount()

    private var loader: PageLoader<TwoStepStatus> {
        PageLoader { [server] in try await server.twoStepStatus() }
    }

    /// The person has turned the second step on while the page was still loading.
    @Test(arguments: [nil, Failure.network])
    func aLateAnswerDoesNotReplaceANewerOne(late: Failure?) async {
        let loader = loader
        let (reached, isOpen) = (Gate(), Gate())
        server.change {
            $0.failure = late
            $0.beforeAnswer = { _ in
                await reached.open()
                await isOpen.wait()
            }
        }
        let loading = Task { await loader.load() }
        await reached.wait()
        server.change { ($0.beforeAnswer, $0.failure, $0.status) = (nil, nil, .active(backupCodes: 9)) }

        await loader.load()
        await isOpen.open()
        await loading.value

        #expect(loader.value == .active(backupCodes: 9))
        #expect(loader.failure == nil)
    }

    @Test
    func aValueStaysWhenALaterRequestFails() async {
        let loader = loader
        server.change { $0.failure = .network }
        await loader.load()
        #expect(loader.value == nil)
        #expect(loader.failure == .network)

        server.change { $0.failure = nil }
        await loader.load()
        #expect(loader.value == .off)
        #expect(loader.failure == nil)

        server.change { $0.failure = .server }
        await loader.load()
        #expect(loader.value == .off)
        #expect(loader.failure == .server)
    }
}
