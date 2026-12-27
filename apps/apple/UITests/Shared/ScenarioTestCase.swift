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

    /// The address of the server.
    let server = address ?? ""

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(Self.address == nil, "INVENTARIO_SERVER is not set. tools/test.sh --ui starts a server.")
    }

    /// Keeps a picture of the app. `tools/test.sh` puts it into a file with this name, so a name is used once.
    func keepPicture(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
