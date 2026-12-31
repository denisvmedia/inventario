import CoreImage.CIFilterBuiltins
import Foundation
import Testing

@testable import InventarioCore

/// The photos of the camera until somebody uses them.
@Suite(.timeLimit(.minutes(5)))
struct CaptureTests {
    private let names = FileName.Defaults(photo: "Photo", document: "Document")
    private let form = ItemForm.Subject.new(UUID())

    private func store(_ folder: Folder) -> CaptureStore {
        CaptureStore(folder.accounts, of: DataOwner(scope: "scope", account: "user"))
    }

    @Test
    func thePhotosAreThereAfterARestartInTheirOrder() async throws {
        let folder = try Folder()
        let captures = store(folder).folder(for: form)
        // The camera can deliver a later photo first.
        for number in [2, 11, 1] {
            _ = try await captures.keep(Picture.jpeg(), number: number, isDocument: number == 2)
        }

        let shots = store(folder).folder(for: form).shots()

        #expect(shots.map(\.number) == [1, 2, 11])
        #expect(shots.map(\.isDocument) == [false, true, false])
        #expect(store(folder).folder(for: .new(UUID())).shots().isEmpty)
        #expect(await captures.picture(of: shots[0], longerSide: 20)?.width == 20)

        captures.remove(shots[1])
        #expect(captures.shots().map(\.number) == [1, 11])
        captures.removeAll()
        #expect(captures.shots().isEmpty)
    }

    /// The names of the folders are checksums, so items of two inventories never share one.
    @Test
    func eachPlaceHasItsOwnPhotos() async throws {
        let folder = try Folder()
        let owner = DataOwner(scope: "scope", account: "user")
        let targets = [
            UploadTarget(owner: owner, inventory: "home", entity: "1"),
            UploadTarget(owner: owner, inventory: "office", entity: "1"),
            UploadTarget(owner: owner, inventory: "home", entity: "1", kind: .area)
        ]
        _ = try await store(folder).folder(for: targets[0]).keep(Picture.jpeg(), number: 1, isDocument: false)

        #expect(targets.map { store(folder).folder(for: $0).shots().count } == [1, 0, 0])
    }

    @Test
    func aPhotoGoesOnlyWhenTheQueueHasIt() async throws {
        let bench = try await UploadBench()
        await bench.server.stop()
        let queue = bench.open()
        let captures = store(try Folder()).folder(for: form)
        let photo = try await captures.keep(Picture.jpeg(), number: 1, isDocument: false)
        let paper = try await captures.keep(Picture.jpeg(), number: 2, isDocument: true)

        #expect(await queue.take([.shot(photo), .shot(paper)], to: .item, names: names).isEmpty)

        #expect(captures.shots().isEmpty)
        #expect(await queue.records.map(\.title) == ["Photo.jpg", "Photo.jpg"])
        #expect(await queue.records.map(\.mimeType) == ["image/jpeg", "image/jpeg"])
        #expect(await queue.records.map(\.isDocument) == [false, true])
    }

    @Test
    func aPhotoThatCannotBeCopiedStays() async throws {
        let captures = store(try Folder()).folder(for: form)
        let shot = try await captures.keep(Picture.jpeg(), number: 1, isDocument: false)
        let nowhere = URL(filePath: "/nowhere/photo")

        await #expect(throws: Failure.storage) { try await PickedFile.shot(shot).stage(at: nowhere, names) }
        #expect(captures.shots() == [shot])
    }

    @Test
    func aPageOfAScanBelongsToTheDocuments() async throws {
        let folder = try Folder()
        let page = PickedFile.page { try Picture.jpeg().write(to: $0) }

        let file = try await page.stage(at: folder.file("page"), names)

        #expect(file.title == "Photo.jpg")
        #expect(file.isDocument)
        #expect(PickedFile(isPhoto: true) { _ in throw Failure.storage }.asDocument.isDocument)
    }

    /// The label is a small part of a large photo.
    @Test
    func aCodeIsFoundOnAPicture() async throws {
        let folder = try Folder()
        let link = "https://inventory.example.org/g/home/commodities/1"
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(link.utf8)
        let code = try #require(filter.outputImage).transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let page = CIImage(color: .white).cropped(to: CGRect(x: -900, y: -600, width: 3000, height: 2200))
        let picture = code.composited(over: page)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try CIContext().writeJPEGRepresentation(of: picture, to: folder.file("label"), colorSpace: space)
        try Picture.jpeg().write(to: folder.file("other"))
        try Data("text".utf8).write(to: folder.file("text"))

        #expect(try await CodeReader.texts(in: folder.file("label")) == [link])
        #expect(try await CodeReader.texts(in: folder.file("other")).isEmpty)
        #expect(try await CodeReader.texts(in: folder.file("text")).isEmpty)

        // The second reader has its turn when the first one finds nothing and when it fails, and only then.
        #expect(try await CodeReader.texts(in: folder.file("label")) { _ in [] } == [link])
        #expect(try await CodeReader.texts(in: folder.file("label")) { _ in throw Failure.storage } == [link])
        #expect(try await CodeReader.texts(in: folder.file("label")) { _ in ["first"] } == ["first"])
        #expect(try await CodeReader.texts(in: folder.file("other")) { _ in [] }.isEmpty)
        await #expect(throws: CancellationError.self) {
            try await CodeReader.texts(in: folder.file("label")) { _ in throw CancellationError() }
        }
    }
}
