import Foundation
import Testing

@testable import InventarioCore

final class SavedNameVectors: VectorRunner {
    override static var file: String { "file-names.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        .text(
            SavedName.of(
                title: try vector.text("title"), id: try vector.text("id"), extension: try vector.textOrNil("extension")
            )
        )
    }
}

struct SavedNameTests {
    private func name(_ title: String, _ type: String) throws -> String {
        try Attachment(["id": "f1", "attributes": ["title": .text(title), "mime_type": .text(type)]]).fileName
    }

    @Test(arguments: [
        ("Receipt", "application/pdf", "Receipt.pdf"), ("Bike", "image/jpeg", "Bike.jpg"),
        ("Bike.JPEG", "image/jpeg", "Bike.JPEG"), ("Bike", "image/heic", "Bike.heic"),
        // A type can have several endings.
        ("Scan.tif", "image/tiff", "Scan.tif"), ("Notes", "text/plain", "Notes.txt"), ("Ride", "video/mp4", "Ride.mp4"),
        ("Letter", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", "Letter.docx"),
        ("data", "application/x-nobody-knows", "data"), ("data.bin", "", "data.bin"), ("v1.2", "text/plain", "v1.2.txt")
    ])
    func theTypeGivesTheExtension(title: String, type: String, expected: String) throws {
        #expect(try name(title, type) == expected)
    }

    /// A file system refuses a name of more than 255 bytes. A Russian letter has two.
    @Test
    func aLongTitleIsCutBeforeItsExtension() throws {
        let long = String(repeating: "я", count: 300)

        #expect(try name(long, "application/pdf") == String(repeating: "я", count: 100) + ".pdf")
        #expect(try name(long + ".pdf", "application/pdf") == String(repeating: "я", count: 100) + ".pdf")
        #expect(try name(long, "").utf8.count == 200)
    }

    /// These names mean a folder.
    @Test(arguments: [".", "..", "/", ""])
    func aNameThatIsNoneBecomesTheID(title: String) throws {
        #expect(SavedName.of(title: title, id: "f1", extension: nil) == "f1")
    }
}
