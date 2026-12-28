import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct BackupTests {
    private let home = Inventory.sample("home")
    private static let record = #"{"id":"b","attributes":{"description":"House","status":"completed","file_size":7}}"#

    @Test
    func allOrOnlyChosenLocations() async throws {
        let server = try await StubServer()
        let connection = try Connection.sample(server)
        let location = try Location(["id": "l", "attributes": ["name": "Office"]])
        try await connection.makeBackup(in: home, description: "All")
        try await connection.makeBackup(in: home, description: "Part", locations: [location], includeFiles: false)

        #expect(server.targets == Array(repeating: "POST /api/v1/g/home/exports", count: 2))
        let all: JSONValue = ["type": "full_database", "description": "All", "include_file_data": true]
        let part: JSONValue = [
            "type": "selected_items", "description": "Part", "include_file_data": false,
            "selected_items": [["id": "l", "name": "Office", "type": "location", "include_all": true]]
        ]
        for (index, attributes) in [all, part].enumerated() {
            let body = try JSONValue(json: server.sent(index).body)
            #expect(body == ["data": ["type": "exports", "attributes": attributes]])
        }
        for text in ["  ", String(repeating: "x", count: 501)] {
            await #expect(throws: Failure.invalidFields) {
                try await connection.makeBackup(in: home, description: text)
            }
        }
    }

    @Test
    func anImportResumesWithTheStoredPathAfterARestart() async throws {
        let bench = try await UploadBench(.json(#"{"attributes":{"fileNames":["stored.inb"]}}"#), .status(500))
        let queue = bench.open()
        let target = UploadTarget(owner: UploadBench.owner, inventory: "home", isBackup: true)
        let archive = StagedFile(
            try bench.photo().url, title: "Home.inb", mimeType: "application/octet-stream", isDocument: true
        )
        #expect(await queue.send(archive, to: target).isEmpty)
        #expect(await queue.failures == [.server])
        #expect(await queue.uploads.first?.triesAgain == false)
        #expect(try bench.server.sent(0).text.contains(#"name="file"; filename="Home.inb""#))
        #expect(try bench.server.sent(0).text.contains("application/octet-stream"))
        bench.answer(.json("{}"))
        let second = bench.open()
        await second.retryAll()
        #expect(await second.uploads.isEmpty)
        #expect(bench.paths() == ["uploads/restores", "exports/import", "exports/import"])
        let attributes: JSONValue = [
            "description": "Home.inb", "source_file_name": "Home.inb", "source_file_path": "stored.inb"
        ]
        let body = try JSONValue(json: bench.server.sent(2).body)
        #expect(body == ["data": ["type": "exports", "attributes": attributes]])
    }

    @Test
    func pollingFollowsBothJobsAndStopsWhenTheyEnd() async throws {
        let bench = try await UploadBench(
            .json(#"{"data":[{"id":"b","attributes":{"status":"pending"}}]}"#),
            .json(#"{"data":{"id":"b","attributes":{"status":"in_progress"}}}"#), .json(#"{"data":[]}"#),
            .json(#"{"data":\#(Self.record)}"#), .json(#"{"data":[{"id":"r","attributes":{"status":"running"}}]}"#),
            .json(#"{"data":\#(Self.record)}"#),
            .json("""
                {"data":[{"id":"r","attributes":{"status":"completed","options":{"dry_run":true},"commodity_count":4}}]}
                """)
        )
        let connection = try Connection.sample(bench.server)
        #expect(try await connection.backups(in: home).first?.state.isWorking == true)
        #expect(try await connection.backup("b", in: home).isWorking)
        #expect(try await connection.backup("b", in: home).restoring)
        let details = try await connection.backup("b", in: home)
        #expect(!details.isWorking)
        #expect(details.backup.name == "inventario.inb")
        #expect(details.history.first?.trial == true)
        #expect(details.history.first?.items == 4)
    }

    @Test
    func restoreDefaultsToATrialAndTheStrategyIsExplicit() async throws {
        let server = try await StubServer()
        let connection = try Connection.sample(server)
        let backup = try Backup(JSONValue(json: Data(Self.record.utf8)))
        try await connection.restore(backup, in: home)
        try await connection.restore(backup, in: home, way: .replace, trial: false)
        for (index, strategy) in ["merge_add", "full_replace"].enumerated() {
            let body = try JSONValue(json: server.sent(index).body)
            let options: JSONValue = ["strategy": .text(strategy), "dry_run": .flag(index == 0)]
            #expect(body == ["data": ["type": "restores", "attributes": ["description": "House", "options": options]]])
        }
        try await connection.deleteBackup(backup.id, in: home)
        #expect(server.targets == [
            "POST /api/v1/g/home/exports/b/restores", "POST /api/v1/g/home/exports/b/restores",
            "DELETE /api/v1/g/home/exports/b"
        ])
    }

    @Test(arguments: ["arch", "archive"])
    func aSignedDownloadLeavesOnlyWholeFiles(content: String) async throws {
        let link = "/api/v1/files/download/files/f?sig=s"
        let server = try await StubServer { request in
            request.target.hasSuffix("signed-url") ? .json(#"{"attributes":{"url":"\#(link)"}}"#) : .json(content)
        }
        let folder = try Folder()
        let backup = try Backup(JSONValue(json: Data(Self.record.utf8)))
        let connection = try Connection.sample(server)
        let file = folder.file(backup.name)
        if content == "archive" {
            try await connection.download(backup, in: home, to: file)
            #expect(try folder.text(backup.name) == content)
        } else {
            await #expect(throws: Failure.network) { try await connection.download(backup, in: home, to: file) }
            #expect(try folder.names.isEmpty)
        }
        #expect(server.targets == ["GET /api/v1/g/home/exports/b/signed-url", "GET \(link)"])
        #expect(try server.sent(1)["Authorization"] == nil)
    }
}
