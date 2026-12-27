import Foundation
import Testing

@testable import InventarioCore

struct FeedbackMessageTests {
    @Test(.timeLimit(.minutes(5)))
    func aMessageNamesTheAppAndTheSystem() async throws {
        let server = try await StubServer { _ in .status(202, #"{"status": "sent"}"#) }
        let app = AppInfo(infoDictionary: [
            "CFBundleDisplayName": "Inventario", "CFBundleShortVersionString": "1.2", "CFBundleVersion": "34"
        ])

        try await Connection.sample(server).send(
            FeedbackMessage(kind: .bug, text: " It does not open. \n", app: app, system: "iOS 27.2")
        )

        #expect(server.targets == ["POST /api/v1/feedback"])
        #expect(try JSONValue(json: try server.sent(0).body) == [
            "type": "bug", "message": "It does not open.",
            "diagnostics": ["app": "Inventario 1.2 (34)", "system": "iOS 27.2"]
        ])
    }

    /// The limit of the server is in bytes: 5,120 of them are 5,120 Latin letters, or half as many Cyrillic ones.
    @Test(arguments: [("a", 5_000), ("ж", 2_560), ("👍", 1_280)])
    func aLongMessageFitsIntoTheLimitOfTheServer(letter: String, count: Int) {
        let text = FeedbackMessage.cut(String(repeating: letter, count: 6_000))

        #expect(text.count == count)
        #expect(FeedbackMessage.cut(text) == text)
    }
}
