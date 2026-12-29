import Foundation
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// A camera that does what the test says.
final class StubCamera: CameraDevice {
    var isThere = true
    var access = CameraAccess.granted
    /// What the person answers to the question of the system.
    var answer = CameraAccess.granted
    /// What the shutter waits for, one for each photo. Nil is for a photo that is there at once.
    var holds: [Hold?] = []
    var failure: Failure?
    private(set) var shots = 0
    private(set) var runs = 0
    private(set) var zoom: CGFloat = 1
    private(set) var isLit = false
    private(set) var isRunning = false
    private var news: AsyncStream<CameraNews>.Continuation?

    func tell(_ news: CameraNews) { self.news?.yield(news) }

    func ask() async -> Bool {
        access = answer
        return answer == .granted
    }

    func run() -> AsyncStream<CameraNews> {
        runs += 1
        let (stream, news) = AsyncStream.makeStream(of: CameraNews.self)
        self.news = news
        isRunning = true
        news.onTermination = { [weak self] _ in Task { @MainActor in self?.isRunning = false } }
        news.yield(.live(CameraAbilities(hasLight: true, zoom: 0.5...8)))
        return stream
    }

    func shoot() async throws -> Data {
        shots += 1
        let (number, failure) = (shots, failure)
        if number <= holds.count { await holds[number - 1]?.wait() }
        if let failure { throw failure }
        return Data("photo \(number)".utf8)
    }

    func setLight(_ isOn: Bool) { isLit = isOn }
    func setZoom(_ factor: CGFloat) { zoom = factor }
    func focus(at place: CGPoint) {}
    func makePreview() -> UIView { UIView() }
}

/// A camera on the screen, whose photos are in a folder of the test.
@MainActor
struct CameraBench {
    let device = StubCamera()
    let captures = CaptureStore(borrowedIn: .temporaryDirectory.appending(path: "camera-tests-\(UUID().uuidString)"))
    let form = ItemForm.Subject.new(UUID())

    var folder: CaptureFolder { captures.folder(for: form) }

    /// Labels begin with "item" or "area".
    func open(_ purpose: CameraModel.Purpose = .newItem, limit: Int = 5) -> CameraModel {
        // Keep notices visible even when the simulator suspends the test longer than their lifetime.
        // whatIsShownGoesAwayAfterItsTime exercises expiration separately with a running clock.
        let clock = NappingClock(wakesAfter: .zero) { _ in }
        return CameraModel(purpose, limit: limit, device: device, folder: folder, clock: clock) { text in
            text.hasPrefix("item") ? .item(text) : text.hasPrefix("area") ? .area(text) : nil
        }
    }

    /// The camera runs until the test ends.
    func start(_ model: CameraModel) async throws {
        Task { await model.run() }
        try await wait { model.sight == .live }
    }
}

extension CameraEnd {
    /// What is in the files, in their order.
    func contents() async throws -> [String] {
        guard case .files(let shots, let picked) = self else { return [] }
        var contents: [String] = []
        for file in shots.map(PickedFile.shot) + picked {
            let copy = TemporaryFile.picked.url()
            let staged = try await file.stage(at: copy, .shown)
            let text = try String(contentsOf: copy, encoding: .utf8)
            contents.append(staged.isDocument ? "\(text), a document" : text)
            try FileManager.default.removeItem(at: copy)
        }
        return contents
    }

    var label: ItemLabel.Target? { if case .label(let target) = self { target } else { nil } }
}
