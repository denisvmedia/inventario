import XCTest

/// A test of the scenarios in apps/parity/scenarios.toml. It uses a real server, which `tools/test.sh --ui` starts and
/// seeds. After the tests, apps/parity/tools/oracle.py checks what they left on this server.
///
/// The comment `parity:<id>` marks the test of each scenario. All tests of a run share the server, so a test must also
/// pass after the others, and after its own first try.
@MainActor
class ScenarioTestCase: AppTestCase {
    /// The accounts of go/debug/seeddata, which share one password.
    enum Seed {
        static let owner = "admin@test-org.com"
        static let teammate = "teammate@test-org.com"
        static let password = "TestPassword123"
    }

    nonisolated private static let address = ProcessInfo.processInfo.environment["INVENTARIO_SERVER"]
    nonisolated private static let quietAddress = ProcessInfo.processInfo.environment["INVENTARIO_QUIET_SERVER"]

    /// The address of the server.
    var server: String { Self.address ?? "" }
    /// The one of the server for S13. No other test uses it.
    var quietServer: String { Self.quietAddress ?? "" }

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(
            Self.address == nil || Self.quietAddress == nil,
            "INVENTARIO_SERVER or INVENTARIO_QUIET_SERVER is not set. tools/test.sh --ui starts both servers."
        )
    }

    /// Keeps a picture of the app. `tools/test.sh` puts it into a file with this name, so a name is used once.
    func keepPicture(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
