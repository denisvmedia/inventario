import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct ConnectionFilesTests {
    @Test
    func anUploadSendsTheFileAsAForm() async throws {
        let server = try await StubServer { _ in .status(201, #"{"id": "1"}"#) }
        let folder = try Folder()
        try Data("content".utf8).write(to: folder.file("photo"))

        let answer = try await Connection.sample(server).upload(
            [UploadFile(folder.file("photo"), name: "a \"b\"\r\nX: ž.jpg", mimeType: "image/jpeg")], with: Things.create
        )

        #expect(answer["id"].text == "1")
        let request = server.requests[0]
        let type = try #require(request["Content-Type"])
        #expect(type.hasPrefix("multipart/form-data; boundary="))
        let boundary = type.dropFirst("multipart/form-data; boundary=".count)
        #expect(request["X-CSRF-Token"] == "csrf-A")
        #expect(request.text == [
            "--\(boundary)", "Content-Disposition: form-data; name=\"file\"; filename=\"a %22b%22%0D%0AX: ž.jpg\"",
            "Content-Type: image/jpeg", "", "content", "--\(boundary)--", ""
        ].joined(separator: "\r\n"))
    }

    @Test
    func aMissingFileIsAProblemOfTheStorage() async throws {
        let server = try await StubServer()
        let file = UploadFile(try Folder().file("photo"), name: "photo", mimeType: "image/jpeg")

        await #expect(throws: Failure.storage) {
            try await Connection.sample(server).upload([file], with: Things.create)
        }
        #expect(server.requests.isEmpty)
    }

    @Test
    func aFileComesWithTheSession() async throws {
        let server = try await StubServer { _ in .json("content") }
        let folder = try Folder()

        let connection = try Connection.sample(server, prefix: "/proxy")
        try await connection.fetch(Things.export, at: "/api/v1/data-exports/1", to: folder.file("a"))

        #expect(try folder.text("a") == "content")
        #expect(server.targets == ["GET /proxy/api/v1/data-exports/1"])
        #expect(server.requests[0]["Authorization"] == "Bearer access-A")
    }

    /// The link is bound to the refresh token, so a renewal would make it useless.
    @Test
    func aSignedLinkGetsNoAccessTokenAndRenewsNothing() async throws {
        let server = try await StubServer { _ in .status(401) }
        let folder = try Folder()
        let connection = try Connection.sample(server, session: .sample(isExpired: true))
        let link = "/api/v1/files/download/files/1?exp=1&sig=x"

        await #expect(throws: Failure.credentials) {
            try await connection.fetch(Things.file, at: link, to: folder.file("a"))
        }

        #expect(server.targets == ["GET \(link)"])
        #expect(server.requests[0]["Authorization"] == nil)
        #expect(server.requests[0]["Cookie"] == "refresh_token=refresh-A")
        #expect(try folder.names.isEmpty)
    }

    @Test(arguments: [
        "https://127.0.0.1:%d/api/v1/data-exports/1", "http://localhost:%d/api/v1/data-exports/1",
        "http://person@127.0.0.1:%d/api/v1/data-exports/1", "http://127.0.0.1:1/api/v1/data-exports/1",
        "//127.0.0.1:%d/api/v1/data-exports/1", "/api/v1/auth/logout", "/api/v1/data-exports/../auth",
        "/api/v1/data-exports/%2e%2e", "/api/v1/data-exports/1/2", "/data-exports/1", "data-exports/1", ""
    ])
    func aFileComesOnlyFromItsOperationOnThisServer(address: String) async throws {
        let server = try await StubServer()
        let address = address.replacing("%d", with: "\(server.port)")

        await #expect(throws: Failure.unexpected) {
            try await Connection.sample(server).fetch(Things.export, at: address, to: Folder().file("a"))
        }
        #expect(server.requests.isEmpty)
    }
}
