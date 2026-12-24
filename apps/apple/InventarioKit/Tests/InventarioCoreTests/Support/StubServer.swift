import Foundation
import Network
import Testing

/// An HTTP server on this Mac. The rules about lost answers depend on what the system reports about real connections,
/// so the tests need one.
final class StubServer: Sendable {
    struct Request: Sendable {
        let method: String
        /// The path and the query as they were sent.
        let target: String
        let headers: [(name: String, value: String)]
        let body: Data
        /// Counts the connections that were opened. Two requests with the same number came through one.
        let connection: Int

        subscript(header: String) -> String? {
            headers.first { $0.name.caseInsensitiveCompare(header) == .orderedSame }?.value
        }

        var text: String { String(bytes: body, encoding: .utf8) ?? "" }
    }

    typealias Handler = @Sendable (Request) async -> Reply

    private struct State {
        var requests: [Request] = []
        var connections: [NWConnection] = []
        var connectionCount = 0
    }

    private let listener: NWListener
    private let handler: Handler
    private let state = Watched(State())
    private let queue = DispatchQueue(label: "stub-server")

    /// `tls` is the identity of an HTTPS server.
    init(tls: NWProtocolTLS.Options? = nil, _ handler: @escaping Handler = { _ in .json("{}") }) async throws {
        let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        self.handler = handler
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        let states = AsyncStream<NWListener.State> { continuation in
            listener.stateUpdateHandler = { continuation.yield($0) }
        }
        listener.start(queue: queue)
        for await state in states {
            switch state {
            case .ready: return
            case .failed(let error), .waiting(let error): throw error
            default: continue
            }
        }
    }

    deinit {
        listener.cancel()
        state.value.connections.forEach { $0.forceCancel() }
    }

    var port: Int { Int(listener.port?.rawValue ?? 0) }
    var address: String { "http://127.0.0.1:\(port)" }
    var requests: [Request] { state.value.requests }
    var connectionCount: Int { state.value.connectionCount }
    var targets: [String] { requests.map { "\($0.method) \($0.target)" } }

    /// Stops listening, so that the port refuses connections.
    func stop() async {
        await withCheckedContinuation { continuation in
            listener.stateUpdateHandler = { if case .cancelled = $0 { continuation.resume() } }
            listener.cancel()
        }
        hangUp()
    }

    /// Ends the connections that are open now.
    func hangUp() {
        state.change { state in
            defer { state.connections = [] }
            return state.connections
        }.forEach { $0.cancel() }
    }

    /// The request with this number, which has arrived already.
    func sent(_ index: Int, sourceLocation: SourceLocation = #_sourceLocation) throws -> Request {
        let requests = requests
        return try #require(requests.indices.contains(index) ? requests[index] : nil, sourceLocation: sourceLocation)
    }

    /// The request with this number, as soon as it has arrived.
    @discardableResult
    func request(_ index: Int) async throws -> Request {
        try await state.first { $0.requests.count > index }.requests[index]
    }

    /// Waits until somebody has opened a connection.
    func connection() async throws {
        try await state.first { $0.connectionCount > 0 }
    }

    private func accept(_ connection: NWConnection) {
        let number = state.change { state in
            state.connections.append(connection)
            state.connectionCount += 1
            return state.connectionCount
        }
        connection.start(queue: queue)
        Task { [weak self] in
            var buffer = Data()
            while let request = await Self.read(from: connection, number, &buffer) {
                guard let self, await self.answer(request, on: connection) else { break }
            }
            connection.cancel()
        }
    }

    private func answer(_ request: Request, on connection: NWConnection) async -> Bool {
        state.change { $0.requests.append(request) }
        for part in await handler(request).parts {
            switch part {
            case .bytes(let data): await Self.send(data, on: connection)
            case .pause(let latch): await latch.wait()
            case .end: return false
            }
        }
        return true
    }

    // MARK: Bytes

    private static func read(from connection: NWConnection, _ number: Int, _ buffer: inout Data) async -> Request? {
        while true {
            if let request = parse(&buffer, number) { return request }
            guard let data = await receive(from: connection) else { return nil }
            buffer.append(data)
        }
    }

    private static func parse(_ buffer: inout Data, _ connection: Int) -> Request? {
        guard let end = buffer.firstRange(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(bytes: buffer[..<end.lowerBound], encoding: .utf8) ?? ""
        let lines = head.components(separatedBy: "\r\n")
        let start = lines[0].split(separator: " ")
        guard start.count > 1 else { return nil }
        let headers = lines.dropFirst().compactMap { line -> (name: String, value: String)? in
            guard let colon = line.firstIndex(of: ":") else { return nil }
            return (String(line[..<colon]), line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }
        let length = headers.first { $0.name.lowercased() == "content-length" }.flatMap { Int($0.value) } ?? 0
        guard buffer.distance(from: end.upperBound, to: buffer.endIndex) >= length else { return nil }
        let rest = buffer.index(end.upperBound, offsetBy: length)
        let body = Data(buffer[end.upperBound..<rest])
        buffer = Data(buffer[rest...])
        return Request(
            method: String(start[0]), target: String(start[1]), headers: headers, body: body, connection: connection
        )
    }

    private static func receive(from connection: NWConnection) async -> Data? {
        await withCheckedContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
    }

    private static func send(_ data: Data, on connection: NWConnection) async {
        await withCheckedContinuation { continuation in
            connection.send(content: data, completion: .contentProcessed { _ in continuation.resume() })
        }
    }
}

/// What the server does with a request.
struct Reply: Sendable {
    enum Part: Sendable {
        case bytes(Data)
        case pause(Latch)
        /// Closes the connection.
        case end
    }

    var parts: [Part]

    static func status(_ status: Int, _ body: String = "", headers: [String] = []) -> Reply {
        whole(status, Data(body.utf8), headers: ["Content-Type: application/json"] + headers)
    }

    static func json(_ body: String, headers: [String] = []) -> Reply { .status(200, body, headers: headers) }

    static func whole(_ status: Int, _ body: Data, headers: [String] = []) -> Reply {
        Reply(parts: [.bytes(head(status, body.count, headers) + body)])
    }

    /// Sends the start of the content and the rest after `latch` is open. Without a type the system would hold the
    /// answer back until it has enough of the content to guess one.
    static func slow(
        _ first: String, then rest: String, after latch: Latch, type: String = "application/json"
    ) -> Reply {
        let (first, rest) = (Data(first.utf8), Data(rest.utf8))
        let head = head(200, first.count + rest.count, ["Content-Type: \(type)"])
        return Reply(parts: [.bytes(head + first), .pause(latch), .bytes(rest)])
    }

    /// Takes the request and says nothing.
    static let silence = Reply(parts: [])
    /// Takes the request and closes the connection.
    static let hangUp = Reply(parts: [.end])

    private static func head(_ status: Int, _ length: Int, _ headers: [String]) -> Data {
        let lines = ["HTTP/1.1 \(status) Status", "Content-Length: \(length)"] + headers
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }
}
