import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct ConnectionFilesTests {
    private func form(_ boundary: Substring) -> URL { .temporaryDirectory.appending(path: "upload-\(boundary)") }

    private func photo(in folder: Folder) throws -> UploadFile {
        try Data("content".utf8).write(to: folder.file("photo"))
        return UploadFile(folder.file("photo"), name: "photo", mimeType: "image/jpeg")
    }

    @Test
    func anUploadSendsTheFileAsAForm() async throws {
        let server = try await StubServer { _ in .status(201, #"{"id": "1"}"#) }
        let folder = try Folder()
        try Data("content".utf8).write(to: folder.file("photo"))

        let answer = try await Connection.sample(server).upload(
            [UploadFile(folder.file("photo"), name: "a \"b\"\r\nX: ž.jpg", mimeType: "image/jpeg")], with: Things.create
        )

        #expect(answer["id"].text == "1")
        let request = try server.sent(0)
        let type = try #require(request["Content-Type"])
        #expect(type.hasPrefix("multipart/form-data; boundary="))
        let boundary = type.dropFirst("multipart/form-data; boundary=".count)
        #expect(request["X-CSRF-Token"] == "csrf-A")
        #expect(!FileManager.default.fileExists(atPath: form(boundary).path()))
        #expect(request.text == [
            "--\(boundary)", "Content-Disposition: form-data; name=\"file\"; filename=\"a %22b%22%0D%0AX: ž.jpg\"",
            "Content-Type: image/jpeg", "", "content", "--\(boundary)--", ""
        ].joined(separator: "\r\n"))
    }

    @Test
    func aFormIsRemovedAfterAFailure() async throws {
        let server = try await StubServer { _ in .hangUp }
        let folder = try Folder()
        let file = try photo(in: folder)

        await #expect(throws: Failure.network) {
            try await Connection.sample(server).upload([file], with: Things.create)
        }

        let type = try #require(try server.sent(0)["Content-Type"])
        #expect(!FileManager.default.fileExists(atPath: form(type.split(separator: "=")[1]).path()))
    }

    @Test
    func theFilesOfAnAppThatHasEndedAreRemoved() throws {
        let folder = try Folder()
        for file in TemporaryFile.allCases.map({ $0.url(in: folder.url) }) + [
            folder.file("upload-notes"), folder.file("photo"), folder.file("other-\(UUID().uuidString)")
        ] {
            try Data().write(to: file)
        }

        TemporaryFile.removeLeftovers(in: folder.url)

        #expect(try folder.names.map { $0.prefix(6) } == ["other-", "photo", "upload"])
        #expect(TemporaryFile.form.url().deletingLastPathComponent().path() == URL.temporaryDirectory.path())
    }

    @Test
    func anUploadTellsWhenItsFilesStartToLeave() async throws {
        let server = try await StubServer { request in
            if request.target.hasSuffix("refresh") { return .signedIn("B") }
            return request["Authorization"] == "Bearer access-B" ? .json("{}") : .status(401)
        }
        let before = Watched<[Int]>([])
        let folder = try Folder()

        _ = try await Connection.sample(server).upload([photo(in: folder)], with: Things.create) {
            before.change { $0.append(server.requests.count) }
        }

        // The first attempt is refused, and the second one comes after the renewal.
        #expect(before.value == [0, 2])
        #expect(server.requests.count == 3)
    }

    @Test
    func anUploadThatCannotBeWrittenDownIsNotSent() async throws {
        let server = try await StubServer()
        let folder = try Folder()

        await #expect(throws: Failure.storage) {
            try await Connection.sample(server).upload([photo(in: folder)], with: Things.create) {
                throw Failure.storage
            }
        }
        #expect(server.requests.isEmpty)
    }

    @Test(arguments: [false, true])
    func onlyARecognitionHasALimitForTheWholeUpload(recognizes: Bool) async throws {
        let held = Latch()
        let server = try await StubServer { _ in
            await held.wait()
            return .json("{}")
        }
        let clock = TestClock()
        let (connection, folder) = (try Connection.sample(server, clock: clock), try Folder())
        let file = try photo(in: folder)
        let upload = Task { try await connection.upload([file], with: Things.create, recognizes: recognizes) }
        try await server.request(0)

        if recognizes {
            try await clock.hasSleeper(for: .seconds(180))
            clock.advance(by: .seconds(180))
            await #expect(throws: Failure.network) { try await upload.limitedValue }
            held.open()
        } else {
            #expect(clock.rests.isEmpty)
            clock.advance(by: .seconds(3600))
            held.open()
            _ = try await upload.limitedValue
        }
    }

    @Test
    func aFileHasNoLimitForTheWholeTransfer() async throws {
        let held = Latch()
        let server = try await StubServer { _ in
            await held.wait()
            return .json("{}")
        }
        let clock = TestClock()
        let (connection, folder) = (try Connection.sample(server, clock: clock), try Folder())
        let loading = Task {
            try await connection.fetch(Things.export, at: "/api/v1/data-exports/1", to: folder.file("a"))
        }
        try await server.request(0)

        // This is the wait for the start of the answer.
        try await clock.hasSleeper(for: .seconds(10))
        #expect(clock.rests == [.seconds(10)])
        held.open()

        _ = try await loading.limitedValue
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
        #expect(try server.sent(0)["Authorization"] == "Bearer access-A")
    }

    @Test(arguments: [
        ("Content-Type: image/jpeg", "image/jpeg"), ("Content-Type: Image/PNG; charset=binary", "image/png"),
        ("content-type: ;", nil), ("X-Type: image/jpeg", nil)
    ])
    func aFileTellsTheTypeThatTheServerNames(header: String, expected: String?) async throws {
        let server = try await StubServer { _ in .whole(200, Data(repeating: 7, count: 2_000), headers: [header]) }
        let (connection, folder) = (try Connection.sample(server), try Folder())

        let type = try await connection.fetch(Things.export, at: "/api/v1/data-exports/1", to: folder.file("a"))

        #expect(type == expected)
    }

    @Test
    func aFileOverTheLimitIsNotSaved() async throws {
        let server = try await StubServer { _ in .json("content") }
        let folder = try Folder()

        for link in ["/api/v1/files/download/files/1?sig=x", "/api/v1/files/download/files/1"] {
            await #expect(throws: Failure.tooLarge) {
                try await Connection.sample(server).fetch(Things.file, at: link, to: folder.file("a"), limit: 6)
            }
        }

        #expect(server.requests.count == 2)
        #expect(try folder.names.isEmpty)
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
        #expect(try server.sent(0)["Authorization"] == nil)
        #expect(try server.sent(0)["Cookie"] == "refresh_token=refresh-A")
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
