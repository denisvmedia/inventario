import Testing

@testable import InventarioApp
@testable import InventarioCore

struct ItemPhotoTests {
    private let cover = ItemCover(fileID: "p2", thumbnails: nil)

    @Test
    func theCoverComesFirst() throws {
        let files = try [
            Attachment.sample("p1"), .sample("d1", type: "application/pdf"), .sample("p2"), .sample("p3")
        ]

        #expect(ItemPhoto.all(cover, in: files).map(\.id) == ["p2", "p1", "p3"])
        #expect(ItemPhoto.all(nil, in: files).map(\.id) == ["p1", "p2", "p3"])
    }

    @Test
    func theCoverIsThereBeforeTheFiles() throws {
        #expect(ItemPhoto.all(cover, in: nil).map(\.id) == ["p2"])
        #expect(ItemPhoto.all(cover, in: try [.sample("p1")]).map(\.id) == ["p2", "p1"])
        #expect(ItemPhoto.all(nil, in: nil).isEmpty)
    }

    @Test
    func aCoverThatHasBecomeADocumentIsNoPhoto() throws {
        let files = try [Attachment.sample("p2", type: "application/pdf"), .sample("p1")]

        #expect(ItemPhoto.all(cover, in: files).map(\.id) == ["p1"])
    }
}
