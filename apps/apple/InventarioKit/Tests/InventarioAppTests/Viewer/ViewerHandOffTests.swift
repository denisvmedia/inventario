import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

/// Files that go to another app or to a place that the person chooses.
extension ViewerModelTests {
    /// The share sheet of an iPad points at the button that has opened it.
    @Test
    func theBarsAreThereForThePhotoThatIsShared() async throws {
        let (model, _) = try await viewer([try photo("a")])
        model.share()
        model.enlarge(true)
        #expect(!model.hasControls)
        try await wait { model.handOff != nil }
        #expect(model.hasControls)
        model.shared()
        #expect(!model.hasControls)
    }

    @Test
    func oneFileAtATimeGoesToAnotherApp() async throws {
        let (model, _) = try await viewer([try document("a")])
        try await wait { model.page(0).content != nil || model.page(0).hasNothing }
        let before = store.now.copies

        model.share()
        #expect(model.isPreparing)
        model.save()
        try await wait { model.handOff != nil }
        guard case .share(let copy) = model.handOff else {
            Issue.record("It is saved")
            return
        }
        #expect(copy.lastPathComponent == "Paper.pdf")
        #expect(store.now.copies == before.union([copy]))

        model.shared()
        #expect(model.handOff == nil)
        #expect(store.now.copies == before)
    }

    @Test
    func aSavedFileIsToldAndItsCopyIsGone() async throws {
        let (model, _) = try await viewer([try photo("a")])
        model.save()
        try await wait { model.fileToSave != nil }

        model.saved(.success(URL(filePath: "/elsewhere/Photo a.jpg")))
        #expect(told(.Viewer.fileSaved))
        #expect(model.fileToSave == nil)
        #expect(store.now.copies.isEmpty)

        model.save()
        try await wait { model.fileToSave != nil }
        model.saved(.failure(CocoaError(.fileWriteOutOfSpace)))
        #expect(told(Failure.storage.text))
        #expect(store.now.copies.isEmpty)
    }

    @Test
    func aFileThatCannotBeLoadedIsTold() async throws {
        store.change { $0.failure = .network }
        let (model, _) = try await viewer([try photo("a")])
        model.share()
        try await wait { !model.isPreparing }
        #expect(model.handOff == nil)
        #expect(told(Failure.network.text))
    }

    @Test
    func aViewerThatIsGoneLeavesNoFiles() async throws {
        let (model, _) = try await viewer([try document("a"), try document("b")])
        try await wait { !store.now.copies.isEmpty }
        model.share()
        try await wait { model.handOff != nil }

        model.end()
        #expect(store.now.copies.isEmpty)
        try await wait { store.now.calls.contains("trim") }
    }

    /// The person has closed the viewer while a large file was on its way to another app.
    @Test
    func aCopyForAViewerThatIsGoneIsDiscarded() async throws {
        let (model, _) = try await viewer([try photo("a")])
        let hold = Hold()
        store.change { $0.hold = hold.wait }
        model.share()
        try await wait { store.now.calls.contains("copy a") }

        model.end()
        hold.end()
        try await Task.sleep(for: .milliseconds(50))

        #expect(model.handOff == nil)
        #expect(store.now.copies.isEmpty)
        #expect(banners.current == nil)
    }
}
