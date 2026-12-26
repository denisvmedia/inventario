import Foundation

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
    /// For a request that begins, renews or ends a session: its answer cannot be asked for again. The system counts the
    /// time in which the app is suspended as silence, and would end the request before it reads an answer that is
    /// there. So only the time for everything counts, which allows for a suspension.
    static let session = Patience(idle: .seconds(24 * 3600), total: .seconds(60))

    static func upload(recognizes: Bool) -> Patience { recognizes ? .recognition : .transfer }

    /// How long a read waits for the start of its answer before it is asked once more.
    static let firstWait = Duration.seconds(10)
    /// An alarm that is later than this was held up, usually because the app was suspended. A busy device can be this
    /// late, too, and then the request only has a little more time.
    static let lateness = Duration.milliseconds(100)
    /// How long an app that was held up has to read an answer that has arrived in the meantime.
    static let catchUp = Duration.seconds(5)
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

/// Where the content of an answer goes.
struct Target: Sendable {
    let file: URL
    /// The most bytes that it may have.
    var limit: Int?
    /// Gets the number of bytes that have arrived, again and again, on any thread.
    var progress: (@Sendable (Int) -> Void)?
}

/// What the server said to a request.
struct Answer: Sendable, Confidential {
    let response: HTTPURLResponse
    /// Empty when the content went to a file.
    let body: Data

    var isSuccess: Bool { (200..<300).contains(response.statusCode) }

    /// The type that the server names, such as `image/jpeg`, without its parameters.
    var mimeType: String? {
        let header = response.value(forHTTPHeaderField: "Content-Type") ?? ""
        let type = header.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces).lowercased()
        return type.isEmpty ? nil : type
    }

    var failure: Failure { Failure(status: response.statusCode, answer: body) }

    /// The body as an object. A plain list is under "data".
    func content() throws(Failure) -> JSONValue {
        guard isSuccess else { throw failure }
        guard !body.allSatisfy({ " \t\r\n".utf8.contains($0) }) else { return [:] }
        return switch try JSONValue(json: body) {
        case .object(let object): .object(object)
        case .list(let list): ["data": .list(list)]
        case .null, .text: [:]
        case .flag, .number: throw .unexpected
        }
    }
}

/// Why a request has no answer.
enum Unanswered: Error, Equatable {
    /// The caller has gone, or the connection was closed.
    case canceled
    /// `left` tells whether the server can have received the request.
    case failed(Failure, left: Bool)
}
