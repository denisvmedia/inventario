import Foundation
import Synchronization

/// A temporary inventory, never shared with the operator or a later visitor.
package final class Borrowed: Sendable {
    private let discarded = Mutex(0)
    package var filesNotSent: Int { discarded.withLock { $0 } }

    package let connections: Connections
    package let active: Connections.Active
    package let account: Account
    package let queue: UploadQueue
    package let until: ContinuousClock.Instant
    fileprivate let root: URL
    fileprivate let lifetime: Duration

    fileprivate init(
        _ answer: JSONValue, for user: String, at endpoint: Endpoint, client: AppClient, clock: any Clock<Duration>
    ) async throws {
        let account = try Account(answer[Session.Field.user])
        guard account.id == user, let seconds = answer[Session.Field.lifetime].int, (1...31_536_000).contains(seconds)
        else { throw Failure.unexpected }
        let session = Session(
            account: account, access: Secret(try answer.needed(Session.Field.access)), refresh: nil,
            csrf: Secret(try answer.needed(Session.Field.csrf)), expiresAt: Date().addingTimeInterval(Double(seconds))
        )
        self.account = account
        lifetime = .seconds(seconds)
        until = .now.advanced(by: lifetime)
        root = TemporaryFile.picked.url()
        let folders = AccountFolders(lasting: root.appending(path: "local"), cache: root.appending(path: "cache"))
        connections = Connections(client: client, store: MemorySessionStore(), clock: clock)
        active = await connections.openBorrowed(session, at: endpoint, folders: folders)
        queue = UploadQueue(connections, folders: folders)
    }

    fileprivate func close(expired: Bool) async {
        await connections.closeBorrowed(active, expired: expired)
        let count = await queue.keepOnly([])
        discarded.withLock { $0 = count }
        try? active.folders.keepOnly([])
        try? FileManager.default.removeItem(at: root)
    }
}

/// One at a time across all windows. A sign-out joins an opening request, even if its screen has already gone.
actor SupportSessions {
    private var opening: Task<Borrowed, any Error>?
    private var current: Borrowed?
    private var expiry: Task<Void, Never>?
    private var observation: Task<Void, Never>?
    private var ending: Task<Void, Never>?

    func start(
        _ user: String, from connection: Connection, client: AppClient, clock: any Clock<Duration>
    ) async throws -> Borrowed {
        guard opening == nil, current == nil, ending == nil else { throw Failure.conflict }
        let task = Task {
            let answer = try await connection.api(OfficeCalls.act, user, body: [:])
            return try await Borrowed(answer, for: user, at: connection.endpoint, client: client, clock: clock)
        }
        opening = task
        defer { if opening == task { opening = nil } }
        let session = try await task.value
        guard opening == task, ending == nil else { throw CancellationError() }
        current = session
        let scope = session.active.scope
        expiry = Task {
            do {
                try await clock.sleep(for: session.lifetime)
                await end(scope: scope, expired: true)
            } catch {}
        }
        observation = Task {
            for await state in await session.connections.updates() {
                if case .active(let active) = state, active.hasEnded {
                    await end(scope: scope, expired: true)
                    return
                }
            }
        }
        return session
    }

    func unsent() async -> Int {
        guard let current else { return 0 }
        for await state in await current.queue.updates() { return state.uploads.count }
        return 0
    }

    func end(scope: String? = nil, expired: Bool = false) async {
        if let scope, scope != current?.active.scope { return }
        if let ending { return await ending.value }
        guard opening != nil || current != nil else { return }
        expiry?.cancel()
        observation?.cancel()
        let task = Task { [opening, current] in
            let session: Borrowed?
            if let current { session = current } else { session = try? await opening?.value }
            await session?.close(expired: expired)
        }
        ending = task
        opening = nil
        await task.value
        current = nil
        ending = nil
        expiry = nil
        observation = nil
    }
}
