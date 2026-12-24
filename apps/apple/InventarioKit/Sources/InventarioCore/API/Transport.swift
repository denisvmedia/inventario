import Foundation
import Synchronization

/// How long a request may take.
struct Patience: Sendable, Equatable {
    /// How long nothing may arrive or leave.
    var idle: Duration
    /// How long everything may take together.
    var total: Duration?

    static let call = Patience(idle: .seconds(45), total: .seconds(180))
    /// The length of a transfer depends on the file. It ends when the other side goes silent.
    static let transfer = Patience(idle: .seconds(45))
    /// The server answers when the model has looked at every picture.
    static let recognition = Patience(idle: .seconds(120), total: .seconds(180))

    /// How long a read waits for the start of its answer before it is asked once more.
    static let firstWait = Duration.seconds(10)
}

/// One request. Its headers and its body carry tokens and passwords.
struct Call: Sendable, Confidential {
    enum Body: Sendable {
        case empty
        case json(JSONValue)
        case form(MultipartForm)
    }

    let method: HTTPMethod
    let url: URL
    var body = Body.empty
    var headers: [String: String] = [:]
    var patience = Patience.call
}

/// What the server said to a request.
struct Answer: Sendable, Confidential {
    let response: HTTPURLResponse
    /// Empty when the content went to a file.
    let body: Data

    var isSuccess: Bool { (200..<300).contains(response.statusCode) }
}

/// Why a request has no answer.
enum Unanswered: Error, Equatable {
    /// The caller has gone, or the connection was closed.
    case canceled
    /// `left` tells whether the server can have received the request.
    case failed(Failure, left: Bool)
}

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

    /// Streams the content of a successful answer to `target`, where it replaces a file that is there. The body of
    /// another answer is in the result, and there is no file.
    func download(_ call: Call, to target: URL) async throws(Unanswered) -> Answer {
        guard await gate.enter() else { throw .canceled }
        defer { Task { [gate] in await gate.leave() } }
        let part = target.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).part")
        defer { try? FileManager.default.removeItem(at: part) }
        let answer = try await read(call, to: part)
        if answer.isSuccess, rename(part.path(percentEncoded: false), target.path(percentEncoded: false)) != 0 {
            throw .failed(.storage, left: true)
        }
        return answer
    }

    /// A kept connection can be dead, for example after the device slept or left the Wi-Fi. So a read that gets no
    /// answer soon is asked one more time, on a new session and with the usual patience. Only a read is safe to
    /// repeat.
    private func read(_ call: Call, to file: URL? = nil) async throws(Unanswered) -> Answer {
        let first = session
        if let answer = try await exchange(call, on: first, to: file, firstWait: Patience.firstWait) { return answer }
        if session === first, !isClosed {
            session = URLSession(configuration: configuration)
            first.finishTasksAndInvalidate()
        }
        var call = call
        call.patience.total = call.patience.total.map { $0 - Patience.firstWait }
        return try await exchange(call, on: session, to: file)
    }

    private func exchange(
        _ call: Call, on session: URLSession, to file: URL? = nil
    ) async throws(Unanswered) -> Answer {
        guard let answer = try await exchange(call, on: session, to: file, firstWait: nil) else {
            throw .failed(.network, left: true)
        }
        return answer
    }

    /// Nil when the request has left and no answer has begun within `firstWait`.
    private func exchange(
        _ call: Call, on session: URLSession, to file: URL?, firstWait: Duration?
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
        let exchange = Exchange(file: file)
        task.delegate = exchange
        running.insert(task)
        defer { running.remove(task) }
        let silence = alarm(after: firstWait) { exchange.giveUp(.silence, task) }
        let exhaustion = alarm(after: call.patience.total) { exchange.giveUp(.exhaustion, task) }
        defer {
            silence?.cancel()
            exhaustion?.cancel()
        }
        let outcome = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                exchange.start(task, onAnswer: { silence?.cancel() }, onEnd: { continuation.resume(returning: $0) })
            }
        } onCancel: {
            task.cancel()
        }
        guard !isClosed, !Task.isCancelled else { throw .canceled }
        return try outcome.get()
    }

    private func alarm(after wait: Duration?, _ ring: @escaping @Sendable () -> Void) -> Task<Void, Never>? {
        wait.map { wait in
            Task { [clock] in
                if (try? await clock.sleep(for: wait)) != nil { ring() }
            }
        }
    }

    private static func request(_ call: Call) -> URLRequest {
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

/// Follows one task of a session from its start to its end.
private final class Exchange: NSObject, URLSessionDataDelegate, Sendable {
    typealias Outcome = Result<Answer?, Unanswered>

    enum Reason {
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
        /// Nil until the metrics arrive.
        var hasLeft: Bool?
        /// Set when the task has ended before `start`. That happens when its caller is canceled in this moment.
        var early: Outcome?
    }

    /// Only a hostile server sends more in a JSON answer.
    private static let largestBody = 64 << 20
    /// The part of a refusal that is read. The code of the server is at its start.
    private static let largestRefusal = 16 << 10

    private let file: URL?
    private let state = Mutex(State())

    init(file: URL?) {
        self.file = file
    }

    func start(
        _ task: URLSessionTask, onAnswer: @escaping @Sendable () -> Void, onEnd: @escaping @Sendable (Outcome) -> Void
    ) {
        let early = state.withLock { state in
            if state.early == nil { (state.onAnswer, state.onEnd) = (onAnswer, onEnd) }
            return state.early
        }
        if let early { onEnd(early) } else { task.resume() }
    }

    func giveUp(_ reason: Reason, _ task: URLSessionTask) {
        let isOver = state.withLock { state in
            if state.ending != nil || reason == .silence && state.response != nil { return false }
            state.ending = .gaveUp(reason)
            return true
        }
        if isOver { task.cancel() }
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
        let (onAnswer, isWanted) = state.withLock { ($0.onAnswer, open(response, in: &$0)) }
        onAnswer?()
        completionHandler(isWanted ? .allow : .cancel)
    }

    private func open(_ response: URLResponse, in state: inout State) -> Bool {
        guard state.ending == nil else { return false }
        guard let response = response as? HTTPURLResponse else {
            state.ending = .failed(.unexpected)
            return false
        }
        state.response = response
        guard let file, (200..<300).contains(response.statusCode) else { return true }
        do {
            try Data().write(to: file)
            state.output = try FileHandle(forWritingTo: file)
            return true
        } catch {
            state.ending = .failed(.storage)
            return false
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let isWanted = state.withLock { keep(data, in: &$0) }
        if !isWanted { dataTask.cancel() }
    }

    private func keep(_ data: Data, in state: inout State) -> Bool {
        guard state.ending == nil else { return false }
        if let output = state.output {
            do {
                try output.write(contentsOf: data)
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
        let hasLeft = metrics.transactionMetrics.contains { $0.requestStartDate != nil }
        state.withLock { $0.hasLeft = hasLeft }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (onEnd, outcome) = state.withLock { state in
            try? state.output?.close()
            defer { (state.onAnswer, state.onEnd) = (nil, nil) }
            let outcome = Self.outcome(of: state, error)
            if state.onEnd == nil { state.early = outcome }
            return (state.onEnd, outcome)
        }
        onEnd?(outcome)
    }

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
        case (_, _, let error as URLError) where error.code == .cancelled:
            return .failure(.canceled)
        case (_, _, let error as URLError):
            return .failure(.failed(Failure(error), left: hasLeft))
        case (_, _, _?):
            return .failure(.failed(.network, left: hasLeft))
        case (_, nil, nil):
            return .failure(.failed(.unexpected, left: hasLeft))
        }
    }
}
