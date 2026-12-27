/// A message to the people who run the server.
public struct FeedbackMessage: Sendable, Equatable {
    public static let longestText = 5_000
    /// The server counts bytes, and a letter can have several.
    static let mostBytes = 5 * 1_024

    let kind: FeedbackKind
    let text: String
    /// The app and the system it was written on.
    let app: String
    let system: String

    /// `system` is the name of the system with its version, such as "iOS 27.2".
    public init(kind: FeedbackKind, text: String, app: AppInfo, system: String) {
        self.kind = kind
        self.text = text.trimmed
        self.app = "\(app.name) \(app.version) (\(app.build))"
        self.system = system
    }

    /// The beginning of a text that the server takes.
    public static func cut(_ text: String) -> String {
        var text = text.cut(to: longestText)
        while text.utf8.count > mostBytes { text.removeLast() }
        return text
    }
}

extension Connection {
    public func send(_ message: FeedbackMessage) async throws {
        _ = try await api(FeedbackBox.send, body: [
            "type": .text(message.kind.rawValue), "message": .text(message.text),
            "diagnostics": ["app": .text(message.app), "system": .text(message.system)]
        ])
    }
}
