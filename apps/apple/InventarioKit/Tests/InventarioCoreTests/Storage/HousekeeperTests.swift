import Foundation
import Testing

@testable import InventarioCore

/// Follows real connections, because the danger is in the order of their states.
@Suite(.timeLimit(.minutes(5)))
struct HousekeeperTests {
    private let folder: Folder

    init() throws {
        folder = try Folder()
    }

    /// Runs the housekeeper until `body` returns. `uploads` are the owners of files that wait for the server, and
    /// `onDrop` runs when the housekeeper drops some of them.
    private func keepHouse(
        for connections: Connections, uploads: [DataOwner] = [], onDrop: @escaping @Sendable () -> Void = {},
        _ body: (House) async throws -> Void
    ) async throws {
        let house = House(uploads: uploads)
        let folders = folder.accounts
        let work = Task {
            await Housekeeper(connections, folders: folders).run { kept in
                onDrop()
                return house.state.change { state in
                    let gone = state.uploads.filter { !kept.contains(.account($0)) && !kept.contains(.scope($0.scope)) }
                    state.uploads.removeAll(where: gone.contains)
                    return gone.count
                }
            } lost: { count in
                house.state.change { $0.lost.append(count) }
            }
        }
        defer { work.cancel() }
        try await body(house)
    }

    private func leaveFile(of owner: DataOwner) {
        LocalCopy<String>("note", of: owner, in: folder.accounts).write("text")
    }

    private func hasFile(of owner: DataOwner) -> Bool {
        LocalCopy<String>("note", of: owner, in: folder.accounts).read() != nil
    }

    private func waitUntilGone(_ owner: DataOwner) async throws {
        for _ in 0..<2000 where hasFile(of: owner) { try await Task.sleep(for: .milliseconds(5)) }
        try #require(!hasFile(of: owner))
    }

    private let person = DataOwner(scope: "scope", account: "user")
    private let other = DataOwner(scope: "scope", account: "other")
    private let elsewhere = DataOwner(scope: "away", account: "user")

    @Test
    func aStartWithASessionDeletesTheFilesOfOthers() async throws {
        let server = try await StubServer()
        let connections = try await Connections.sample(server)
        [person, other, elsewhere].forEach(leaveFile)

        try await keepHouse(for: connections, uploads: [person, other]) { house in
            try await waitUntilGone(other)
            try await waitUntilGone(elsewhere)
            #expect(hasFile(of: person))
            #expect(try await house.state.first { !$0.lost.isEmpty }.lost == [1])
            #expect(house.state.value.uploads == [person])
        }
    }

    /// The session can have ended without the person: the server was restored, or the password changed.
    @Test
    func aColdStartWithoutASessionDeletesNothing() async throws {
        let server = try await StubServer()
        let store = TestStore()
        try store.write(SavedConnection(server, session: nil, hasEnded: true))
        let connections = Connections(client: .sample, store: store, clock: TestClock())
        let owners = [person, other, elsewhere]
        owners.forEach(leaveFile)

        try await keepHouse(for: connections, uploads: [person]) { house in
            try await connections.restore()
            try await Task.sleep(for: .milliseconds(200))
            for owner in owners { #expect(hasFile(of: owner)) }
            #expect(house.state.value.uploads == [person])
            #expect(house.state.value.lost.isEmpty)
        }
    }

    @Test
    func aColdStartWithoutAServerDeletesNothing() async throws {
        let connections = Connections(client: .sample, store: TestStore(), clock: TestClock())
        leaveFile(of: person)

        try await keepHouse(for: connections) { _ in
            try await connections.restore()
            try await Task.sleep(for: .milliseconds(200))
            #expect(hasFile(of: person))
        }
    }

    /// Before the first unlock of a device, nobody can say whether somebody is signed in.
    @Test
    func aStartThatCannotReadTheStoreDeletesNothing() async throws {
        let connections = Connections(client: .sample, store: LockedStore(), clock: TestClock())
        leaveFile(of: person)

        try await keepHouse(for: connections, uploads: [person]) { house in
            await #expect(throws: Failure.storage) { try await connections.restore() }
            try await Task.sleep(for: .milliseconds(200))
            #expect(hasFile(of: person))
            #expect(house.state.value.lost.isEmpty)
        }
    }

    /// The person swipes the app away while it waits for the server. The question has said that the files go.
    @Test
    func theNextStartEndsASignOutThatWasCutShort() async throws {
        let (store, answers) = (TestStore(), Latch())
        let server = try await StubServer { _ in
            await answers.wait()
            return .status(204)
        }
        let first = try await Connections.sample(server, store: store)
        leaveFile(of: person)
        let exit = Task { [first] in try await first.signOut(of: try #require(await first.active)) }
        try await store.forgets("scope")
        defer {
            exit.cancel()
            answers.open()
        }

        let next = Connections(client: .sample, store: store, clock: TestClock())
        try await keepHouse(for: next, uploads: [person]) { house in
            try await next.restore()
            try await waitUntilGone(person)
            #expect(try await house.state.first { !$0.lost.isEmpty }.lost == [1])
        }
    }

    /// A deletion of many files takes a while, and the app can end in the middle of it.
    @Test
    func aStartWithoutASessionEndsAnEarlierDeletion() async throws {
        let server = try await StubServer()
        let store = TestStore()
        try store.write(SavedConnection(server, session: nil, hasEnded: true))
        let connections = Connections(client: .sample, store: store, clock: TestClock())
        leaveFile(of: person)
        let left = ["lasting", "cache"].map { folder.file("\($0)/accounts/removed/1") }
        for folder in left { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

        try await keepHouse(for: connections) { _ in
            for removed in left.map({ $0.deletingLastPathComponent() }) {
                while try !Folder.names(in: removed).isEmpty { try await Task.sleep(for: .milliseconds(5)) }
            }
            #expect(hasFile(of: person))
        }
    }

    @Test
    func anotherPersonOnTheSameServerFindsNothing() async throws {
        let server = try await StubServer { _ in .signedIn("B") }
        let store = TestStore()
        try store.write(SavedConnection(server, session: nil, hasEnded: true))
        let connections = Connections(client: .sample, store: store, clock: TestClock())
        try await connections.restore()
        leaveFile(of: other)

        try await keepHouse(for: connections, uploads: [other, other]) { house in
            _ = try await connections.connection.login(email: "person@example.org", password: Secret("p"))
            let owner = try #require(await connections.active?.owner)
            #expect(owner.scope == other.scope)
            #expect(owner.account != other.account)
            try await waitUntilGone(other)
            #expect(try await house.state.first { !$0.lost.isEmpty }.lost == [2])
        }
    }

    @Test
    func aSignOutDeletesTheFiles() async throws {
        let server = try await StubServer { _ in .status(204) }
        let connections = try await Connections.sample(server)
        leaveFile(of: person)

        try await keepHouse(for: connections, uploads: [person]) { house in
            _ = try await house.state.first { $0.uploads == [person] }
            try await connections.signOut(of: try #require(await connections.active))
            try await waitUntilGone(person)
            #expect(try await house.state.first { !$0.lost.isEmpty }.lost == [1])
        }
    }

    /// The files that wait are in the folders, and what sends them would fail when they disappear first.
    @Test
    func theUploadsGoBeforeTheFolders() async throws {
        let server = try await StubServer()
        let connections = try await Connections.sample(server)
        leaveFile(of: other)
        let (folders, other) = (folder.accounts, other)
        let wasThere = Watched<Bool?>(nil)

        try await keepHouse(for: connections, uploads: [other]) {
            wasThere.change { $0 = LocalCopy<String>("note", of: other, in: folders).read() != nil }
        } _: { _ in
            try await waitUntilGone(other)
            #expect(wasThere.value == true)
        }
    }

    /// The person signs in again and finds their drafts.
    @Test
    func aSessionThatEndsKeepsTheFiles() async throws {
        let server = try await StubServer { _ in .status(401) }
        let connections = try await Connections.sample(server)
        leaveFile(of: person)

        try await keepHouse(for: connections, uploads: [person]) { house in
            await #expect(throws: (any Error).self) { try await connections.connection.api(Things.list) }
            #expect(await connections.active?.account == nil)
            try await Task.sleep(for: .milliseconds(200))
            #expect(hasFile(of: person))
            #expect(house.state.value.lost.isEmpty)
        }
    }
}

/// The Keychain of a device that nobody has unlocked since it started.
private struct LockedStore: SessionStore {
    func read() throws -> SavedConnection? { throw Failure.storage }
    func write(_ value: SavedConnection) throws { throw Failure.storage }
    func clear() throws { throw Failure.storage }
}

/// What the housekeeper has done with the uploads.
private final class House: Sendable {
    struct State {
        var uploads: [DataOwner]
        var lost: [Int] = []
    }

    let state: Watched<State>

    init(uploads: [DataOwner]) {
        state = Watched(State(uploads: uploads))
    }
}
