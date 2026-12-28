import XCTest

/// Only tools/gallery.sh sets this variable, on a fresh simulator with its own in-memory server.
/// Ordinary UI runs use their own fixtures and never prepare material for the gallery.
@MainActor
class GalleryCase: ScenarioTestCase {
    nonisolated private static let form = ProcessInfo.processInfo.environment["INVENTARIO_GALLERY"]

    override func setUpWithError() throws {
        #if targetEnvironment(simulator)
        try XCTSkipUnless(Self.form != nil, "Run tools/gallery.sh for the screenshot gallery.")
        let server = ProcessInfo.processInfo.environment["INVENTARIO_SERVER"]
        try XCTSkipUnless(server == "http://127.0.0.1:33470", "The gallery requires a disposable smoke server.")
        try super.setUpWithError()
        #else
        throw XCTSkip("The gallery uses dedicated simulators only.")
        #endif
    }

    /// The synchronous test body runs on the main actor. XCTest setup runs outside it.
    func orientForGallery() {
        if Self.form == "tablet-landscape" { XCUIDevice.shared.orientation = .landscapeLeft }
    }

    /// The file name after the prefix matches the Android gallery. Check the actual window before attaching it.
    func scene(_ name: String, showing element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        see(element, file: file, line: line)
        let wide = Self.form == "tablet-landscape"
        wait("The gallery window has the wrong orientation", file: file, line: line) {
            let frame = self.app.frame
            return !frame.isEmpty && (frame.width > frame.height) == wide
        }
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        XCTAssertEqual(phone, Self.form == "phone-portrait", file: file, line: line)
        keepPicture("gallery-" + name)
    }
}
