import CoreGraphics
import Foundation
import Testing

@testable import InventarioCore

struct PictureTests {
    private func key(_ fileID: String, _ size: CoverSize = .row) -> PictureMemory.Key {
        PictureMemory.Key(fileID: fileID, size: size)
    }

    // MARK: Memory

    @Test
    func memoryStaysWithinItsLimitHoweverLongTheListIs() {
        let picture = Picture.make(width: 100, height: 100)
        let limit = picture.bytesPerRow * picture.height * 20
        let memory = PictureMemory(limit: limit)

        for number in 0..<5_000 {
            memory.keep(picture, as: key("\(number)"))
            #expect(memory.picture(key("0")) != nil)
        }

        #expect(memory.bytes == limit)
        #expect(memory.picture(key("4999")) != nil)
        // The first one was used all the time.
        #expect(memory.picture(key("4980")) == nil)
        #expect(memory.picture(key("4981")) != nil)
        memory.keep(picture, as: key("4999"))
        #expect(memory.bytes == limit)
        memory.removeAll()
        #expect(memory.bytes == 0 && memory.picture(key("0")) == nil)
    }

    @Test
    func aPictureThatIsTooLargeForMemoryIsNotKept() {
        let memory = PictureMemory(limit: 100)

        memory.keep(Picture.make(), as: key("photo"))

        #expect(memory.bytes == 0)
    }

    @Test
    func theBestOtherSizeStandsIn() {
        let memory = PictureMemory(limit: 1 << 20)
        let (small, large) = (Picture.make(), Picture.make())
        memory.keep(small, as: key("photo", .row))
        #expect(memory.closest(to: key("photo", .detail)) === small)

        memory.keep(large, as: key("photo", .detail))

        #expect(memory.closest(to: key("photo", .tile)) === large)
        #expect(memory.closest(to: key("photo", .row)) === small)
        #expect(memory.closest(to: key("other", .row)) == nil)
    }

    // MARK: Decoding

    @Test(arguments: [(1, false, false), (3, true, true), (6, true, false), (8, false, true)])
    func aPhotoIsUprightAndNoLargerThanAskedFor(orientation: Int, right: Bool, bottom: Bool) async throws {
        let folder = try Folder()
        let data = Picture.jpeg(width: 1200, height: 900, orientation: orientation)
        try data.write(to: folder.file("photo"))

        let decoding = Task.detached { PictureFile.decode(folder.file("photo"), longerSide: 360) }
        let picture = try #require(await decoding.value)

        let isOnItsSide = orientation > 4
        #expect(picture.width == (isOnItsSide ? 270 : 360))
        #expect(picture.height == (isOnItsSide ? 360 : 270))
        for quarter in [(false, false), (true, false), (false, true), (true, true)] {
            #expect(picture.isRed(right: quarter.0, bottom: quarter.1) == (quarter == (right, bottom)), "\(quarter)")
        }
    }

    @Test
    func aSmallPhotoIsNotEnlarged() async throws {
        let folder = try Folder()
        try Picture.jpeg().write(to: folder.file("photo"))

        let picture = await Task.detached { PictureFile.decode(folder.file("photo"), longerSide: 360) }.value

        #expect(picture?.width == 40)
    }
}

struct FileLinkTests {
    @Test
    func aStoredFileHasNoLinks() throws {
        let file = try InventarioCore.Attachment.sample(size: 7)
        #expect(file.addresses?.original == Links.original("photo"))

        let stored = try JSONEncoder().encode(file)

        #expect(try !#require(String(data: stored, encoding: .utf8)).contains("sig="))
        let restored = try JSONDecoder().decode(InventarioCore.Attachment.self, from: stored)
        #expect(restored.id == "photo" && restored.title == "Title" && restored.mimeType == "image/jpeg")
        #expect(restored.size == 7 && restored.addresses == nil && restored.preview != nil)
    }

    private func value(_ text: String) throws -> JSONValue { try JSONValue(json: Data(text.utf8)) }

    @Test
    func aSizeThatIsMissingIsReplacedByTheClosestOne() throws {
        func links(_ text: String) throws -> [String?] {
            let thumbnails = Thumbnails(try value(text))
            return CoverSize.allCases.map(thumbnails.link)
        }

        #expect(try links(#"{"small": "s", "medium": "m", "large": "l"}"#) == ["s", "m", "l"])
        #expect(try links(#"{"small": "", "medium": "m", "large": "l"}"#) == ["m", "m", "l"])
        #expect(try links(#"{"small": "s", "medium": " ", "large": "l"}"#) == ["s", "l", "l"])
        #expect(try links(#"{"small": "s", "medium": "m"}"#) == ["s", "m", "m"])
        #expect(try links(#"{"small": "s"}"#) == ["s", "s", "s"])
        #expect(try links("{}") == [nil, nil, nil])
    }

    @Test
    func anItemWithoutAPhotoHasNoCover() throws {
        #expect(try ItemCover(value(#"{"file_id": "1", "thumbnails": {"large": "l"}}"#))?.fileID == "1")
        #expect(try ItemCover(value(#"{"file_id": "1", "thumbnails": {}}"#)) == nil)
        #expect(try ItemCover(value(#"{"file_id": "", "thumbnails": {"large": "l"}}"#)) == nil)
        #expect(ItemCover(.null) == nil)
    }

    @Test
    func onlyAPhotoThatTheServerCanShrinkHasAPreview() throws {
        let files = try InventarioCore.Attachment.list(in: value("""
            {"data": [{"id": "1", "mime_type": "image/png"}, {"id": "2", "mime_type": "image/heic"},
              {"id": "3", "mime_type": "application/pdf"}, {"id": "4", "mime_type": "image/jpeg"}],
             "meta": {"signed_urls": {"1": {"url": "u", "thumbnails": {"small": "s"}},
              "2": {"url": "u", "thumbnails": {}}, "3": {"url": "u", "thumbnails": {}}}}}
            """))

        #expect(files.map { $0.preview?.fileID } == ["1", nil, nil, "4"])
        #expect(files[0].preview?.thumbnails?.small == "s")
        // Nothing is known about the last one, so the server is asked.
        #expect(files[3].addresses == nil && files[3].preview?.thumbnails == nil)
        #expect(files.map { $0.addresses?.original } == ["u", "u", "u", nil])
    }

    /// Whoever knows a link may read the file.
    @Test
    func aLinkIsInNoDescription() throws {
        let cover = ItemCover.sample(signature: "secret")
        let file = try InventarioCore.Attachment.sample(signature: "secret")

        for text in ["\(cover)", String(reflecting: cover), "\(file)", String(reflecting: file)] {
            #expect(!text.contains("secret"))
        }
    }
}
