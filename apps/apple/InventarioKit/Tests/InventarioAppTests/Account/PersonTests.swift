import Foundation
import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(1)))
struct PersonTests {
    private let server = StubAccount()
    private let folder = URL.temporaryDirectory.appending(path: "copies-\(UUID().uuidString)")

    private func person() -> Person {
        Person(server, downloads: CopyDownloads(server) { folder })
    }

    // MARK: - Photo

    @Test
    func onlyAPersonWithAPhotoAsksForIt() async {
        let person = person()
        await person.load()
        #expect(server.requests == ["profile"])
        #expect(person.photo == nil)

        server.change { $0.profile = .sample(hasPhoto: true) }
        await person.load()
        #expect(person.photo?.width == 1)

        server.change { $0.profile = .sample() }
        await person.load()
        #expect(person.photo == nil)
    }

    /// The photo of another device is replaced here while the page is still loading.
    @Test
    func aLateAnswerDoesNotBringTheOldPhotoBack() async throws {
        let person = person()
        server.change { $0.profile = .sample(hasPhoto: true) }
        let (reached, isOpen) = (Gate(), Gate())
        server.change {
            $0.beforeAnswer = { request in
                guard request == "photo" else { return }
                await reached.open()
                await isOpen.wait()
            }
        }
        let loading = Task { await person.load() }
        await reached.wait()
        server.change { ($0.beforeAnswer, $0.photo) = (nil, 9) }

        try await person.setPhoto(URL(filePath: "/picture"))
        await isOpen.open()
        await loading.value

        #expect(person.photo?.width == 9)
    }

    @Test
    func aProfileStaysWhenTheServerIsOutOfReach() async {
        let person = person()
        await person.load()
        server.change { $0.failure = .network }

        await person.load()

        #expect(person.profile == .sample())
        #expect(person.failure == .network)
    }

    // MARK: - Copies of the data

    private func copy(_ id: String) -> PersonalCopy {
        PersonalCopy(id: id, state: .done, requested: nil, items: 1, bytes: 7)
    }

    private var files: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
    }

    private func end(_ downloads: CopyDownloads) async {
        while downloads.current != nil { await Task.yield() }
    }

    @Test
    func aCopyWaitsForItsPlaceAndThenLeavesTheDevice() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let downloads = person().downloads
        try Data("left over".utf8).write(to: folder.appending(path: "old"))
        downloads.isPageInSight = true
        downloads.onArrival = { Issue.record("The page is in sight") }

        downloads.start(copy("1"))
        downloads.start(copy("2"))
        await end(downloads)

        #expect(server.requests == ["download 1"])
        #expect(files == ["inventario.tar.gz"])
        #expect(downloads.arrived?.lastPathComponent == "inventario.tar.gz")
        downloads.finish()
        #expect(files == [])
        #expect(downloads.arrived == nil)
    }

    /// The app has ended before the person has chosen a place.
    @Test
    func aCopyThatIsLeftOverGoesAtTheNextStart() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("left over".utf8).write(to: folder.appending(path: "old"))

        _ = person()

        #expect(files == [])
    }

    @Test
    func aCopyThatArrivesOutOfSightIsAnnounced() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let downloads = person().downloads
        var arrivals = 0
        downloads.onArrival = { arrivals += 1 }

        downloads.start(copy("1"))
        await end(downloads)
        #expect(arrivals == 1)

        server.change { $0.failure = .network }
        downloads.start(copy("2"))
        await end(downloads)
        #expect(arrivals == 1)
        #expect(downloads.failure?.copy == "2")
        #expect(downloads.failure?.failure == .network)
    }
}

/// Opens once for everybody who waits.
actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiting.append($0) }
    }
}
