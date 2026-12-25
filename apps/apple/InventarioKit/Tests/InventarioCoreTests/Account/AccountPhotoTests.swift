import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct AccountPhotoTests {
    /// The picture in the only part of a form.
    private func picture(in body: Data) throws -> CGImage {
        let start = try #require(body.firstRange(of: Data("\r\n\r\n".utf8)))
        let end = try #require(body.lastRange(of: Data("\r\n--".utf8)))
        let source = try #require(CGImageSourceCreateWithData(body[start.upperBound..<end.lowerBound] as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == "public.jpeg")
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    @Test(arguments: [(3_000, 2_000, 512, 341), (900, 1_800, 256, 512), (40, 30, 40, 30)])
    func aPhotoIsSentWithAtMost512Pixels(width: Int, height: Int, newWidth: Int, newHeight: Int) async throws {
        let server = try await StubServer()
        let folder = try Folder()
        try Picture.jpeg(width: width, height: height).write(to: folder.file("photo"))

        let photo = try await Connection.sample(server).setPhoto(folder.file("photo"))

        #expect(server.targets == ["POST /api/v1/auth/me/avatar"])
        let body = try server.sent(0).body
        #expect(body.firstRange(of: Data(#"name="avatar"; filename="avatar.jpg""#.utf8)) != nil)
        let sent = try picture(in: body)
        #expect(sent.size == CGSize(width: newWidth, height: newHeight))
        #expect(photo.size == CGSize(width: newWidth, height: newHeight))
    }

    /// A camera writes the turn of the device next to the picture, and the server does not look at it.
    @Test
    func aPhotoIsSentUpright() async throws {
        let server = try await StubServer()
        let folder = try Folder()
        try Picture.jpeg(width: 400, height: 300, orientation: 6).write(to: folder.file("photo"))

        _ = try await Connection.sample(server).setPhoto(folder.file("photo"))

        let sent = try picture(in: try server.sent(0).body)
        #expect(sent.size == CGSize(width: 300, height: 400))
        #expect(sent.isRed(right: true, bottom: false))
    }

    @Test
    func aFileThatIsNoPictureIsNotSent() async throws {
        let server = try await StubServer()
        let folder = try Folder()
        try Data("text".utf8).write(to: folder.file("photo"))

        await #expect(throws: Failure.photoRefused) {
            try await Connection.sample(server).setPhoto(folder.file("photo"))
        }
        #expect(server.requests.isEmpty)
    }

    @Test(arguments: [(400, Failure.photoRefused), (500, .server)])
    func aRefusedPhotoIsNoMistakeInAForm(status: Int, failure: Failure) async throws {
        let server = try await StubServer { _ in .status(status, "The file is not a supported image") }
        let folder = try Folder()
        try Picture.jpeg(width: 40, height: 30).write(to: folder.file("photo"))

        await #expect(throws: failure) { try await Connection.sample(server).setPhoto(folder.file("photo")) }
    }

    @Test
    func thePhotoOfTheAccountNeedsTheSession() async throws {
        let server = try await StubServer { $0.method == "GET" ? .picture() : .status(204) }
        let connection = try Connection.sample(server)

        let photo = try await connection.photo()
        try await connection.removePhoto()

        #expect(photo.width == 40)
        #expect(server.targets == ["GET /api/v1/auth/me/avatar", "DELETE /api/v1/auth/me/avatar"])
        #expect(try server.sent(0)["Authorization"] == "Bearer access-A")
    }
}

extension CGImage {
    fileprivate var size: CGSize { CGSize(width: width, height: height) }
}
