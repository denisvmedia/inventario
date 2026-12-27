import SwiftUI
import Testing

@testable import InventarioApp
@testable import InventarioCore

/// The camera in a window, which starts and stops it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
struct CameraScreenTests {
    /// Whether the app is on the screen.
    @Observable
    final class Phase {
        var value = ScenePhase.active
    }

    private struct Page: View {
        let model: CameraModel
        let phase: Phase
        let done: (CameraEnd) -> Void

        var body: some View { CameraScreen(model: model, done: done).environment(\.scenePhase, phase.value) }
    }

    private let bench = CameraBench()
    private let phase = Phase()

    @Test
    func theAccessCountsAsSoonAsThePersonComesBackFromSettings() async throws {
        bench.device.access = .denied
        let model = bench.open()
        let window = try HostedWindow(Page(model: model, phase: phase) { _ in })
        defer { window.close() }
        try await wait { model.sight == .denied }

        phase.value = .background
        bench.device.access = .granted
        try await Task.sleep(for: .milliseconds(300))
        phase.value = .active

        try await wait { model.sight == .live }
        #expect(bench.device.runs == 1)
    }

    /// Otherwise the green light of the device stays on.
    @Test
    func theCameraStopsWithItsScreen() async throws {
        let model = bench.open()
        var ends = 0
        let window = try HostedWindow(Page(model: model, phase: phase) { _ in ends += 1 })
        try await wait { model.sight == .live }
        #expect(bench.device.isRunning)

        model.shoot()
        model.finish()
        try await wait { ends == 1 }
        window.window.rootViewController = nil
        window.close()

        try await wait { !bench.device.isRunning }
        #expect(ends == 1)
    }

    /// The app has ended while the camera was open for an item. Its page is open again.
    @Test
    func thePageOfAnItemTakesThePhotosThatAreLeft() async throws {
        let sample = try await SampleUploads(.network)
        let captures = bench.captures.folder(for: sample.target)
        _ = try await captures.keep(Data("photo".utf8), number: 1, isDocument: false)
        let page = Text(verbatim: "Page")
            .attaches(Attaching(), to: sample.target, in: sample.workspace, captures: bench.captures)
            .task { await sample.uploads.run() }
        let window = try HostedWindow(page.environment(sample.uploads))
        defer { window.close() }

        try await wait { sample.uploads.files(for: sample.target).first?.failure == .network }

        #expect(sample.uploads.unsent == 1)
        // The queue has it now.
        #expect(captures.shots().isEmpty)
    }
}
