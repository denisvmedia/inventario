import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

/// The photos and documents that a person adds to a form.
@Suite(.timeLimit(.minutes(5)))
struct FormFileTests {
    private let subject = ItemForm.Subject.new(UUID())

    @Test
    func pickedFilesAreCopiedAndComeBack() async throws {
        let device = try await FormDevice()
        let model = device.open(subject)
        model.add([.sample(), .sample()])
        #expect(model.copying.count == 2)
        #expect(model.asksBeforeLeaving)
        try await wait { model.copying.isEmpty }

        let again = device.open(subject)
        let files = try #require(again.form?.files)
        #expect(files.map(\.title) == ["Bike.jpg", "Bike.jpg"])
        #expect(try Data(contentsOf: again.copy.file(files[0].id)) == Data("picture".utf8))

        again.remove(files[0])
        #expect(!FileManager.default.fileExists(atPath: again.copy.file(files[0].id).path(percentEncoded: false)))
        #expect(again.form?.files.count == 1)
    }

    @Test
    func aFileThatCannotBeCopiedLeavesTheOthersAndTheValues() async throws {
        let device = try await FormDevice()
        let model = device.open(subject)
        model.change { $0.name = "Drill" }
        model.add([PickedFile(isPhoto: true) { _ in throw Failure.network }, .sample()])
        try await wait { model.copying.isEmpty }

        #expect(model.fileFailure == .network)
        #expect(model.form?.files.count == 1)
        #expect(model.form?.values.name == "Drill")
    }

    /// The photo is still in iCloud.
    @Test
    func aSaveWaitsForThePhotosUntilThePersonGivesThemUp() async throws {
        let device = try await FormDevice()
        let cloud = Hold()
        let model = device.open(subject)
        model.change { $0.name = "Drill" }
        model.add([PickedFile(isPhoto: true) { [wait = cloud.wait] file in
            await wait()
            try Data("picture".utf8).write(to: file)
            return .init(name: "Bike.jpg", mimeType: "image/jpeg")
        }])
        _ = model.save()
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.isBusy)
        #expect(device.service.now.saved.isEmpty)

        model.stopCopying(model.copying[0])
        try await wait { model.end != nil }
        cloud.end()

        #expect(device.service.now.saved.map(\.files.count) == [0])
    }

    @Test
    func aFileOfTheServerIsAddedOnce() async throws {
        let device = try await FormDevice()
        let model = device.open(subject)
        let manual = try Attachment.sample("f1", type: "application/pdf")
        model.add(manual)
        model.add(manual)

        #expect(model.form?.files.map(\.attachment?.id) == ["f1"])
    }
}
