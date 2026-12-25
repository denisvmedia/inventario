import InventarioCore
import Synchronization
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(1)))
struct GateModelTests {
    /// A store that nobody can read or empty until it is repaired.
    private final class BrokenStore: SessionStore {
        private let isBroken = Atomic(true)

        func repair() { isBroken.store(false, ordering: .sequentiallyConsistent) }
        func read() throws -> SavedConnection? { try work(); return nil }
        func write(_ value: SavedConnection) throws { try work() }
        func clear() throws { try work() }

        private func work() throws {
            if isBroken.load(ordering: .sequentiallyConsistent) { throw Failure.storage }
        }
    }

    /// A store that takes everything and gives nothing back, as with an item that can never be read.
    private struct UnreadableStore: SessionStore {
        func read() throws -> SavedConnection? { throw Failure.storage }
        func write(_ value: SavedConnection) {}
        func clear() {}
    }

    private func connections(_ store: any SessionStore) -> Connections {
        Connections(plane: .inventory, client: AppClient(device: .iPhone), store: store)
    }

    private func wait(for stage: GateModel.Stage, of model: GateModel) async {
        while model.stage != stage { await Task.yield() }
    }

    @Test
    func theServerIsAskedForOnlyAfterTheStoreHasAnswered() async throws {
        let connections = connections(MemorySessionStore())
        let model = GateModel(connections)
        #expect(model.stage == .starting)

        let follower = Task { await model.follow() }
        await wait(for: .noServer, of: model)

        try await connections.select(try Endpoint("home.example"))
        let active = try #require(await connections.active)
        await wait(for: .ready(active), of: model)
        follower.cancel()
    }

    @Test
    func aStoreThatCannotBeReadIsNotAnAppWithoutAServer() async {
        let store = BrokenStore()
        let model = GateModel(connections(store))
        let follower = Task { await model.follow() }
        await wait(for: .unreadable, of: model)

        #expect(await model.restore() == false)
        #expect(await model.startOver() == false)
        #expect(model.stage == .unreadable)

        store.repair()
        #expect(await model.restore())
        await wait(for: .noServer, of: model)
        follower.cancel()
    }

    @Test
    func aPersonCanStartOver() async {
        let model = GateModel(connections(UnreadableStore()))
        let follower = Task { await model.follow() }
        await wait(for: .unreadable, of: model)

        #expect(await model.startOver())
        await wait(for: .noServer, of: model)
        follower.cancel()
    }

    /// Each window has a gate of its own.
    @Test
    func anotherWindowFollows() async {
        let store = BrokenStore()
        let connections = connections(store)
        let (first, second) = (GateModel(connections), GateModel(connections))
        let followers = [first, second].map { model in Task { await model.follow() } }
        await wait(for: .unreadable, of: first)
        await wait(for: .unreadable, of: second)

        store.repair()
        await first.restore()

        await wait(for: .noServer, of: second)
        followers.forEach { $0.cancel() }
    }
}
