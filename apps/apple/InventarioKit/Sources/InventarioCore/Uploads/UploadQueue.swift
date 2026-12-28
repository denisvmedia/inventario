import Foundation

/// A file that is not on the server yet, as a screen shows it.
public struct Upload: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let target: UploadTarget
    /// Why it has not arrived so far. Nil while nothing has gone wrong.
    public let failure: Failure?
    /// Whether the queue tries it again after an error of the server without being asked.
    public let triesAgain: Bool

    /// The person or the system stopped this batch. The copy stays available for Retry or the next launch.
    public let paused: Bool
    public var needsAttention: Bool { paused || failure != nil }

    public init(
        id: UUID = UUID(), target: UploadTarget, failure: Failure? = nil, triesAgain: Bool = false, paused: Bool = false
    ) {
        self.id = id
        self.target = target
        self.failure = failure
        self.triesAgain = triesAgain
        self.paused = paused
    }
}

/// Sends files while a person does something else. A file stays on the device until the server has it or the person
/// discards it, also when the app ends in between.
///
/// It sends one file at a time, in the order in which they were added, and only those of the account that is signed in.
public actor UploadQueue {
    /// What is in the queue at one moment.
    public struct State: Sendable, Equatable {
        /// In the order in which they were added.
        public var uploads: [Upload] = []
        /// Counts for each place how often the last of its files has arrived. A screen then loads again.
        public var arrivals: [UploadTarget: Int] = [:]

        /// Only files explicitly added or retried in this process request continued processing.
        public var continuing: Set<UUID> = []

        public init() {}
    }

    /// Does the work of one try. The tests bring another one.
    typealias Sender = @Sendable (Connection, UploadTry, Connection.SignedIn) async throws -> Void

    struct Entry {
        var record: UploadRecord
        /// What the disk has.
        var stored: UploadRecord?
        /// False while the copy of the file is being made.
        var isStaged = false
        var isQueued = false
        var continues = false
        var paused = false
        var failure: Failure?
        /// When it is tried again after an error of the server, on the clock of the queue. Nil when it is not.
        var again: Duration?
        /// How many such errors there were since the person has asked for a try or signed in.
        var errors = 0
        /// The sign-in of the last of them.
        var signIn: Int?
    }

    /// The answers of a server, or of a proxy in front of it, that a restart can explain.
    private static let serverErrors: Set<Int> = [500, 502, 503, 504]
    /// The pauses before a file is tried again after such an answer. They are few, because each try can send the whole
    /// file.
    static let pauses: [Duration] = [.seconds(30), .seconds(120), .seconds(480)]
    /// How often the queue looks for files that can be tried again.
    static let interval = Duration.seconds(30)

    var entries: [Entry] = []
    nonisolated let store: UploadStore
    private var arrivals: [UploadTarget: Int] = [:]
    /// Where files have arrived since the last count.
    private var fresh: Set<UploadTarget> = []
    /// Whether everything on the disk is in `entries`.
    private var isLoaded = false
    private var worker: Task<Void, Never>?
    /// Whether something has happened that `worker` may not have seen.
    private var isWanted = false
    private var current: (id: UUID, work: Task<Void, any Error>)?
    private var told = State()
    private var listeners: [UUID: AsyncStream<State>.Continuation] = [:]
    private let connections: Connections
    private let clock: any Clock<Duration>
    /// The time that `clock` has counted.
    private let uptime: @Sendable () -> Duration
    private let now: @Sendable () -> Date
    private let send: Sender

    public init(_ connections: Connections, folders: AccountFolders) {
        self.init(connections, folders: folders, clock: ContinuousClock())
    }

    init(
        _ connections: Connections, folders: AccountFolders, clock: any Clock<Duration>,
        now: @escaping @Sendable () -> Date = { Date() },
        send: @escaping Sender = { try await $0.bring($1, as: $2) }
    ) {
        self.connections = connections
        store = UploadStore(folders: folders)
        self.clock = clock
        uptime = Self.stopwatch(clock)
        self.now = now
        self.send = send
    }

    private static func stopwatch<Watch: Clock<Duration>>(_ clock: Watch) -> @Sendable () -> Duration {
        let start = clock.now
        return { start.duration(to: clock.now) }
    }

    // MARK: What is in it

    /// The state, now and after each change.
    public func updates() -> AsyncStream<State> {
        load()
        let (stream, listener) = AsyncStream.makeStream(of: State.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        listener.onTermination = { [weak self] _ in Task { await self?.forget(id) } }
        listeners[id] = listener
        listener.yield(told)
        return stream
    }

    private func forget(_ id: UUID) {
        listeners[id] = nil
    }

    /// Tells the listeners what is in the queue now. Every change ends with this.
    func tell() {
        for target in fresh where !entries.contains(where: { $0.isQueued && $0.record.target == target }) {
            fresh.remove(target)
            arrivals[target, default: 0] += 1
        }
        var state = State()
        state.arrivals = arrivals
        state.continuing = Set(entries.filter(\.continues).map(\.record.id))
        state.uploads = entries.map { entry in
            Upload(
                id: entry.record.id, target: entry.record.target, failure: entry.failure,
                triesAgain: entry.again != nil, paused: entry.paused
            )
        }
        guard state != told else { return }
        told = state
        listeners.values.forEach { $0.yield(state) }
    }

    /// Reads what the app has left on the disk before it ended. What cannot be read now is read later.
    func load() {
        guard !isLoaded else { return }
        let found = store.read(except: Set(entries.map(\.record.id)))
        isLoaded = found.isComplete
        guard !found.records.isEmpty else { return }
        entries += found.records.map { Entry(record: $0, stored: $0, isStaged: true, isQueued: true) }
        entries.sort { $0.record.number < $1.record.number }
        tell()
    }

    func index(of id: UUID) -> Int? { entries.firstIndex { $0.record.id == id } }

    // MARK: What a person decides

    /// Tries these files again now.
    public func retry(_ ids: Set<UUID>) {
        for index in entries.indices where ids.contains(entries[index].record.id) && entries[index].isStaged {
            entries[index].paused = false
            entries[index].continues = true
            entries[index].failure = nil
            entries[index].again = nil
            entries[index].errors = 0
            entries[index].isQueued = true
        }
        tell()
        work()
    }

    /// The system's Stop button and expiration both interrupt a batch. Keep the durable record, including
    /// any departure time or returned file id, so that Retry can reconcile a lost answer before sending.
    public func pause(_ ids: Set<UUID>) {
        for index in entries.indices where entries[index].continues && ids.contains(entries[index].record.id) {
            entries[index].continues = false
            entries[index].paused = true
            entries[index].isQueued = false
            if current?.id == entries[index].record.id { current?.work.cancel() }
        }
        tell()
    }

    /// Deletes these files from the device. One that is on its way stops.
    public func discard(_ ids: Set<UUID>) {
        for entry in entries where ids.contains(entry.record.id) {
            store.remove(entry.record.id, of: entry.record.target.owner)
            if current?.id == entry.record.id { current?.work.cancel() }
        }
        entries.removeAll { ids.contains($0.record.id) }
        tell()
    }

    /// Deletes the files of every account that does not stay on the device, and returns how many there were.
    public func keepOnly(_ kept: Set<Kept>) -> Int {
        load()
        let lost = Set(entries.filter { !kept.allows($0.record.target.owner) }.map(\.record.id))
        fresh = fresh.filter { kept.allows($0.owner) }
        discard(lost)
        return lost.count
    }

    /// How many files the device loses when this account signs in.
    public func lost(to next: DataOwner) -> Int {
        load()
        return entries.count { $0.record.target.owner != next }
    }

    // MARK: Trying again

    /// Sends what waits, as long as its task runs: at once after each change of the session, and every 30 seconds.
    public func run() async {
        await withDiscardingTaskGroup { group in
            group.addTask { for await _ in await self.connections.updates() { await self.resume() } }
            group.addTask { [clock] in
                while (try? await clock.sleep(for: Self.interval)) != nil { await self.resume() }
            }
        }
    }

    /// Tries again what has failed because of the network, the session or the rate limit, and what has waited long
    /// enough after an error of the server. A new sign-in ends these waits and begins to count the errors anew.
    public func resume() async {
        load()
        if let active = await connections.active, let owner = active.owner,
            let signIn = try? await active.connection.signInNow().get().signIn {
            for index in entries.indices where entries[index].record.target.owner == owner {
                guard entries[index].errors > 0, entries[index].signIn != signIn else { continue }
                entries[index].errors = 0
                entries[index].again = uptime()
            }
        }
        for index in entries.indices where entries[index].isDue(at: uptime()) { entries[index].isQueued = true }
        work()
    }

    /// Returns when nothing is on its way and nothing waits for its turn.
    public func settled() async {
        while let worker { await worker.value }
    }

    func work() {
        isWanted = true
        guard worker == nil else { return }
        worker = Task {
            while isWanted {
                isWanted = false
                while await sendNext() {}
            }
            worker = nil
        }
    }
}

// MARK: - Sending

extension UploadQueue {
    /// Sends the next file of the account that is signed in. False when there is none, or its connection has closed.
    private func sendNext() async -> Bool {
        guard let active = await connections.active, let owner = active.owner,
            let entry = entries.first(where: { $0.isQueued && $0.record.target.owner == owner })
        else { return false }
        let id = entry.record.id
        let start = await active.connection.signInNow()
        guard let position = index(of: id), entries[position].isQueued else { return true }
        let attempt = UploadTry(
            record: entry.record, asset: store.asset(of: entry.record),
            taken: Set(entries.filter { $0.record.id != id }.compactMap(\.record.sent)), now: now
        ) { [weak self] record in
            guard let self else { throw CancellationError() }
            try await self.keep(record)
        }
        let work = Task { [send] in try await send(active.connection, attempt, try start.get()) }
        current = (id, work)
        let result = await work.result
        current = nil
        // The person has discarded it in the meantime.
        guard index(of: id) != nil else { return true }
        switch result {
        case .success:
            entries.removeAll { $0.record.id == id }
            store.remove(id, of: owner)
            fresh.insert(entry.record.target)
        case .failure(let error):
            // The connection was closed. The file waits until its account is open again.
            if work.isCancelled { return true }
            if error is CancellationError { return false }
            let isSignedIn = await connections.active?.owner == owner
            fail(id, error, signIn: try? start.get().signIn, isSignedIn: isSignedIn)
        }
        tell()
        return true
    }

    /// Stores what a try has found out. The id of the file on the server counts also when the disk is full. A departure
    /// does not, because nothing leaves before it is stored.
    private func keep(_ record: UploadRecord) throws {
        guard let index = index(of: record.id) else { throw CancellationError() }
        entries[index].record.sent = record.sent
        if entries[index].stored != record { try store.write(record) }
        entries[index].record = record
        entries[index].stored = record
    }

    private func fail(_ id: UUID, _ error: any Error, signIn: Int?, isSignedIn: Bool) {
        guard let index = index(of: id) else { return }
        let problem = error as? UploadProblem ?? UploadProblem(failure: error as? Failure ?? .unexpected)
        // Whatever has ended the session, the file goes on with the next one.
        entries[index].continues = false
        entries[index].failure = isSignedIn ? problem.failure : .expired
        entries[index].isQueued = false
        entries[index].again = nil
        // Nothing tells whether a backup has arrived, so it is not sent again by itself.
        if isSignedIn, !entries[index].record.target.isBackup,
            problem.status.map(Self.serverErrors.contains) == true {
            entries[index].signIn = signIn
            if entries[index].errors < Self.pauses.count {
                entries[index].again = uptime() + Self.pauses[entries[index].errors]
            }
            entries[index].errors += 1
        }
        guard isSignedIn, problem.failure == .rateLimited else { return }
        // The limit is for the whole account, so its files wait together.
        let owner = entries[index].record.target.owner
        for index in entries.indices where entries[index].isQueued && entries[index].record.target.owner == owner {
            entries[index].isQueued = false
            entries[index].continues = false
            entries[index].failure = .rateLimited
        }
    }
}

extension UploadQueue.Entry {
    /// Whether nobody has to ask for the next try.
    fileprivate func isDue(at time: Duration) -> Bool {
        guard isStaged, !isQueued, !paused else { return false }
        if let again { return again <= time }
        return [.network, .localNetworkDenied, .expired, .rateLimited].contains(failure)
    }
}
