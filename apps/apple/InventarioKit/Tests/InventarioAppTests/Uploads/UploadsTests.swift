import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct UploadsTests {
    private func uploads(_ files: Upload...) -> Uploads {
        var state = UploadQueue.State()
        state.uploads = files
        return Uploads(state: state)
    }

    @Test
    func anInventoryCountsItsOwnFiles() async throws {
        let workspace = try await Workspace.sample()
        let (home, owner) = (workspace.target("1"), workspace.owner)
        let office = UploadTarget(owner: owner, inventory: "office", entity: "1")
        let backup = UploadTarget(owner: owner, inventory: "home", isBackup: true)
        let other = UploadTarget(owner: DataOwner(scope: "other", account: "one"), inventory: "home", entity: "1")
        let uploads = uploads(
            Upload(target: home), Upload(target: home, failure: .network), Upload(target: office, failure: .network),
            Upload(target: backup, failure: .server), Upload(target: other, failure: .network)
        )

        #expect(uploads.files(for: home).count == 2)
        #expect(uploads.files(in: workspace).count == 3)
        #expect(uploads.failed(in: workspace) == 1, "The files of the inventory have no backups")
        #expect(uploads.unsent == 5)
        #expect(uploads.waiting(in: owner.scope) == 4)
    }

    @Test(arguments: [
        (Failure.network, false, "Kept on this device until the server can be reached."),
        (.rateLimited, false, "Kept on this device. The app tries again soon."),
        (.server, true, "Kept on this device. The app tries again soon."),
        (.server, false, "The server has a problem. Try again later."),
        (.tooLarge, false, "The file is larger than the upload limit."),
        (.invalidFields, false, "The server does not accept this file.")
    ])
    func aFileSaysWhyItIsStillHere(failure: Failure, triesAgain: Bool, text: String) async throws {
        let target = try await Workspace.sample().target("1")
        var note = try #require(Upload(target: target, failure: failure, triesAgain: triesAgain).note())
        note.locale = Locale(identifier: "en")
        #expect(String(localized: note) == text)
        #expect(Upload(target: target).note() == nil)
    }

    /// A banner is over any screen, so it says what "until the server can be reached" is about.
    @Test
    func theFirstStuckFileIsTold() async throws {
        let workspace = try await Workspace.sample()
        let uploads = uploads(
            Upload(target: workspace.target("1")), Upload(target: workspace.target("2"), failure: .network),
            Upload(target: workspace.target("3"), failure: .tooLarge)
        )

        let stuck = try #require(uploads.stuck(in: workspace))

        #expect(stuck.target == workspace.target("2"))
        #expect(stuck.text == .Uploads.uploadOffline)
    }

    @Test
    func aRowTellsAboutItsFilesUntilItGoes() async throws {
        let workspace = try await Workspace.sample()
        let (uploads, row, other) = (uploads(), UUID(), UUID())

        uploads.row(row, shows: [workspace.target("1")])
        uploads.row(other, shows: [workspace.target("2")])
        #expect(uploads.isInSight(workspace.target("1")))
        uploads.row(row, shows: nil)

        #expect(!uploads.isInSight(workspace.target("1")))
        #expect(uploads.isInSight(workspace.target("2")))
    }

    @Test
    func itFollowsTheQueue() async throws {
        let sample = try await SampleUploads(.network)
        let (uploads, target) = (sample.uploads, sample.target)
        let work = Task { await uploads.run() }
        defer { work.cancel() }

        uploads.take([.sample()], to: target) { _ in }
        try await wait { uploads.failed(in: sample.workspace) == 1 }

        uploads.retry(uploads.files(for: target))
        try await wait { uploads.arrivals(in: sample.workspace) == 1 }
        #expect(uploads.unsent == 0)
    }

    @Test
    func aFileThatCannotBeCopiedIsTold() async throws {
        let sample = try await SampleUploads()
        let empty = PickedFile(isPhoto: true) { file in
            try Data().write(to: file)
            return .init(name: "Bike.jpg", mimeType: "image/jpeg")
        }
        var told: [Failure] = []

        sample.uploads.take([empty, .sample(), empty], to: sample.target) { told.append($0) }

        try await wait { !told.isEmpty }
        #expect(told == [.invalidFields], "One message for one choice")
    }
}
