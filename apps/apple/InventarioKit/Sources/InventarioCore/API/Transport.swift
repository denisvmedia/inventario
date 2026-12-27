import Foundation
import Synchronization

/// The way to one server. It sends to no other origin, follows no redirect and keeps no cookie, cache or password.
actor Transport {
    /// More than a screen needs at once, so that no request waits for a free connection. The wait would look like the
    /// silence of the server.
    private static let connections = 32
    private static let downloads = 8

    private let endpoint: Endpoint
    private let configuration: URLSessionConfiguration
    private let clock: any Clock<Duration>
    private let gate = Gate(limit: Transport.downloads)
    private var session: URLSession
    private var running: Set<URLSessionTask> = []
    private var isClosed = false

    init(to endpoint: Endpoint, client: AppClient, clock: any Clock<Duration> = ContinuousClock()) {
        self.endpoint = endpoint
        self.clock = clock
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCredentialStorage = nil
        configuration.httpMaximumConnectionsPerHost = Self.connections
        configuration.httpAdditionalHeaders = ["User-Agent": client.userAgent]
        self.configuration = configuration
        session = URLSession(configuration: configuration)
    }

    /// Ends every request. The callers get `Unanswered.canceled`.
    func close() {
        isClosed = true
        running.forEach { $0.cancel() }
        session.invalidateAndCancel()
    }

    /// Sends a request and reads its answer, whatever its status is.
    func send(_ call: Call) async throws(Unanswered) -> Answer {
        if call.method == .get { return try await read(call) }
        return try await exchange(call, on: session)
    }

    /// Sends a request on a connection of its own. A kept connection can be dead without a sign of it, and then
    /// nobody knows whether the server has received the request.
    func sendAlone(_ call: Call) async throws(Unanswered) -> Answer {
        guard !isClosed else { throw .canceled }
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        return try await exchange(call, on: session)
    }

    /// Streams the content of a successful answer to the file of `target`, where it replaces one that is there. The
    /// body of another answer is in the result, and there is no file. Content over the limit is `Failure.tooLarge`.
    func download(_ call: Call, to target: Target) async throws(Unanswered) -> Answer {
        guard await gate.enter() else { throw .canceled }
        defer { Task { [gate] in await gate.leave() } }
        let part = target.file.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).part")
        defer { try? FileManager.default.removeItem(at: part) }
        let answer = try await read(call, to: Target(file: part, limit: target.limit, progress: target.progress))
        if answer.isSuccess, rename(part.path(percentEncoded: false), target.file.path(percentEncoded: false)) != 0 {
            throw .failed(.storage, left: true)
        }
        return answer
    }

    /// A kept connection can be dead, for example after the device slept or left the Wi-Fi. So a read that gets no
    /// answer soon is asked one more time, on a new session and with the usual patience. Only a read is safe to
    /// repeat.
    private func read(_ call: Call, to target: Target? = nil) async throws(Unanswered) -> Answer {
        let first = session
        if let answer = try await exchange(call, on: first, to: target, firstWait: Patience.firstWait) { return answer }
        if session === first, !isClosed {
            session = URLSession(configuration: configuration)
            first.finishTasksAndInvalidate()
        }
        var call = call
        call.patience.total = call.patience.total.map { $0 - Patience.firstWait }
        return try await exchange(call, on: session, to: target)
    }

    private func exchange(
        _ call: Call, on session: URLSession, to target: Target? = nil
    ) async throws(Unanswered) -> Answer {
        guard let answer = try await exchange(call, on: session, to: target, firstWait: nil) else {
            throw .failed(.network, left: true)
        }
        return answer
    }

    /// Nil when the request has left and no answer has begun within `firstWait`.
    private func exchange(
        _ call: Call, on session: URLSession, to target: Target?, firstWait: Duration?
    ) async throws(Unanswered) -> Answer? {
        guard endpoint.owns(call.url) else { throw .failed(.unexpected, left: false) }
        // A task that is created in an invalidated session stops the app.
        guard !isClosed, !Task.isCancelled else { throw .canceled }
        let request = Self.request(call)
        let task = if case .form(let form) = call.body {
            session.uploadTask(with: request, fromFile: form.url)
        } else {
            session.dataTask(with: request)
        }
        let exchange = Exchange(target: target)
        task.delegate = exchange
        running.insert(task)
        defer { running.remove(task) }
        let silence = alarm(after: firstWait) { if exchange.giveUp(.silence) { task.cancel() } }
        let exhaustion = alarm(after: call.patience.total) { if exchange.giveUp(.exhaustion) { task.cancel() } }
        defer {
            silence?.cancel()
            exhaustion?.cancel()
        }
        let outcome = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let isReady = exchange.start(
                    onAnswer: { silence?.cancel() }, onEnd: { continuation.resume(returning: $0) }
                )
                if isReady { task.resume() }
            }
        } onCancel: {
            task.cancel()
        }
        guard !isClosed, !Task.isCancelled else { throw .canceled }
        return try outcome.get()
    }

    /// Calls `ring` after `wait`. The clock goes on while the app is suspended. When the app wakes up after the end of
    /// the wait, an answer can be there that nobody has read, so there is some more time for it.
    private func alarm(after wait: Duration?, _ ring: @escaping @Sendable () -> Void) -> Task<Void, any Error>? {
        wait.map { wait in
            Task { [clock] in
                let slept = try await clock.measure { try await clock.sleep(for: wait) }
                if slept > wait + Patience.lateness { try await clock.sleep(for: Patience.catchUp) }
                ring()
            }
        }
    }

    static func request(_ call: Call) -> URLRequest {
        var request = URLRequest(url: call.url, timeoutInterval: call.patience.idle / .seconds(1))
        request.httpMethod = call.method.rawValue
        request.httpShouldHandleCookies = false
        switch call.body {
        case .empty:
            break
        case .json(let value):
            request.httpBody = value.json
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        case .form(let form):
            request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        }
        for (name, value) in call.headers { request.setValue(value, forHTTPHeaderField: name) }
        return request
    }
}

/// Follows one task of a session from its start to its end. The system, the alarms and the caller can end it at any
/// moment, and exactly one outcome is told.
final class Exchange: NSObject, URLSessionDataDelegate, Sendable {
    typealias Outcome = Result<Answer?, Unanswered>

    enum Reason: Sendable {
        /// No answer has begun.
        case silence
        /// The time for the whole request is over.
        case exhaustion
    }

    /// Why this side has ended the task.
    private enum Ending {
        case gaveUp(Reason)
        case failed(Failure)
        /// The rest of the answer is of no interest.
        case answered
    }

    private struct State {
        var onAnswer: (@Sendable () -> Void)?
        var onEnd: (@Sendable (Outcome) -> Void)?
        var ending: Ending?
        var response: HTTPURLResponse?
        var body = Data()
        var output: FileHandle?
        /// How many bytes have gone to the output.
        var written = 0
        /// Nil until the metrics say it.
        var hasLeft: Bool?
        /// Set when the task has ended before `start`. That happens when its caller is canceled in this moment.
        var early: Outcome?
    }

    /// Only a hostile server sends more in a JSON answer.
    private static let largestBody = 64 << 20
    /// The part of a refusal that is read. The code of the server is at its start.
    private static let largestRefusal = 16 << 10

    private let target: Target?
    private let state = Mutex(State())

    init(target: Target? = nil) {
        self.target = target
    }

    /// Whether the task can start. When it is over already, `onEnd` has got the outcome.
    func start(onAnswer: @escaping @Sendable () -> Void, onEnd: @escaping @Sendable (Outcome) -> Void) -> Bool {
        let early = state.withLock { state in
            if state.early == nil { (state.onAnswer, state.onEnd) = (onAnswer, onEnd) }
            return state.early
        }
        if let early { onEnd(early) }
        return early == nil
    }

    /// Whether this ends the task. An answer that has begun is no silence, and the first reason to end it counts.
    func giveUp(_ reason: Reason) -> Bool {
        state.withLock { state in
            if state.ending != nil || reason == .silence && state.response != nil { return false }
            state.ending = .gaveUp(reason)
            return true
        }
    }

    /// Whether the content of this answer is wanted.
    func begin(_ response: URLResponse) -> Bool {
        let (onAnswer, isWanted) = state.withLock { ($0.onAnswer, open(response, in: &$0)) }
        onAnswer?()
        return isWanted
    }

    /// Whether more content is wanted.
    func take(_ data: Data) -> Bool {
        state.withLock { keep(data, in: &$0) }
    }

    /// Takes the moments when the request went out. There is one for each time that the system has tried, and it is nil
    /// when there was no connection. Without any the system says nothing about the request.
    func measure(_ departures: [Date?]) {
        guard !departures.isEmpty else { return }
        state.withLock { $0.hasLeft = departures.contains { $0 != nil } }
    }

    func end(_ error: (any Error)?) {
        let (onEnd, outcome) = state.withLock { state in
            try? state.output?.close()
            defer { (state.onAnswer, state.onEnd) = (nil, nil) }
            let outcome = Self.outcome(of: state, error)
            if state.onEnd == nil { state.early = outcome }
            return (state.onEnd, outcome)
        }
        onEnd?(outcome)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    /// The certificate of the server is checked as usual. When the server asks for a password in the way of HTTP,
    /// that is its answer: the system would send the request once more, even a write.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard let response = challenge.failureResponse as? HTTPURLResponse, !challenge.protectionSpace.isProxy() else {
            return completionHandler(.performDefaultHandling, nil)
        }
        state.withLock { state in
            state.response = response
            if state.ending == nil { state.ending = .answered }
        }
        completionHandler(.cancelAuthenticationChallenge, nil)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        completionHandler(begin(response) ? .allow : .cancel)
    }

    private func open(_ response: URLResponse, in state: inout State) -> Bool {
        guard state.ending == nil else { return false }
        guard let response = response as? HTTPURLResponse else {
            state.ending = .failed(.unexpected)
            return false
        }
        state.response = response
        guard let target, (200..<300).contains(response.statusCode) else { return true }
        // The length is -1 when the server has not told it.
        guard response.expectedContentLength <= target.limit.map(Int64.init) ?? .max else {
            state.ending = .failed(.tooLarge)
            return false
        }
        do {
            try Data().write(to: target.file)
            state.output = try FileHandle(forWritingTo: target.file)
            return true
        } catch {
            state.ending = .failed(.storage)
            return false
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if !take(data) { dataTask.cancel() }
    }

    private func keep(_ data: Data, in state: inout State) -> Bool {
        guard state.ending == nil else { return false }
        if let output = state.output {
            state.written += data.count
            guard state.written <= target?.limit ?? .max else {
                state.ending = .failed(.tooLarge)
                return false
            }
            do {
                try output.write(contentsOf: data)
                target?.progress?(state.written)
                return true
            } catch {
                state.ending = .failed(.storage)
                return false
            }
        }
        let isSuccess = state.response.map { (200..<300).contains($0.statusCode) } ?? false
        let limit = isSuccess ? Self.largestBody : Self.largestRefusal
        state.body += data.prefix(limit - state.body.count)
        guard state.body.count == limit else { return true }
        state.ending = isSuccess ? .failed(.unexpected) : .answered
        return false
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        measure(metrics.transactionMetrics.map(\.requestStartDate))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        end(error)
    }

    /// The end that a caller has asked for is not known here, so a cancellation is an error like the others.
    private static func outcome(of state: State, _ error: (any Error)?) -> Outcome {
        // Without metrics nobody knows, and then the server can have received the request.
        let hasLeft = state.response != nil || state.hasLeft ?? true
        switch (state.ending, state.response, error) {
        case (.gaveUp(.silence), _, _):
            return hasLeft ? .success(nil) : .failure(.failed(.network, left: false))
        case (.gaveUp(.exhaustion), _, _):
            return .failure(.failed(.network, left: hasLeft))
        case (.failed(let failure), _, _):
            return .failure(.failed(failure, left: hasLeft))
        case (.answered, let response?, _), (nil, let response?, nil):
            return .success(Answer(response: response, body: state.body))
        case (_, _, let error as URLError):
            return .failure(.failed(Failure(error), left: hasLeft))
        case (_, _, _?):
            return .failure(.failed(.network, left: hasLeft))
        case (_, nil, nil):
            return .failure(.failed(.unexpected, left: hasLeft))
        }
    }
}
