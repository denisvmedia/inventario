import InventarioCore
import SwiftUI
import Testing
import UIKit

@testable import InventarioApp

/// The lock in front of an app that has a form in a sheet. The tests send the notifications of the scene themselves.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(5)))
struct LockWindowTests {
    /// Counts what the app does.
    @Observable
    final class Record {
        var starts = 0
        var isSheetOpen = false
        var text = "typed"
    }

    private struct App: View {
        @Bindable var record: Record

        var body: some View {
            Text(verbatim: "Inventory")
                .onAppear { record.starts += 1 }
                .sheet(isPresented: $record.isSheetOpen) { TextField("", text: $record.text) }
        }
    }

    private let bench = LockBench()
    private let record = Record()

    private func show(_ keeper: LockKeeper) throws -> HostedWindow {
        let connections = Connections(
            plane: .inventory, client: AppClient(device: .iPhone), store: MemorySessionStore()
        )
        return try HostedWindow(LockGate(keeper, connections: connections) { [record] in App(record: record) })
    }

    private func curtain(of keeper: LockKeeper, over app: HostedWindow) async throws -> UIWindow {
        let scene = try #require(app.window.windowScene)
        // The app that runs the tests has a lock of its own.
        func find() -> UIWindow? {
            scene.windows.first {
                ($0.rootViewController as? UIHostingController<LockCurtainView>)?.rootView.keeper === keeper
            }
        }
        try await wait { find() != nil }
        return try #require(find())
    }

    private func presentSheet(in app: HostedWindow) async throws {
        let root = try #require(app.window.rootViewController)
        record.isSheetOpen = true
        // The text field exists before UIKit finishes transferring keyboard focus.
        // Wait for the sheet to finish opening before sending the app to the background.
        try await wait {
            guard let sheet = root.presentedViewController else { return false }
            return !sheet.isBeingPresented && !app.fields.isEmpty
        }
    }

    private func send(_ names: Notification.Name..., to app: HostedWindow) {
        for name in names { NotificationCenter.default.post(name: name, object: app.window.windowScene) }
    }

    private func leaveAndComeBack(_ app: HostedWindow) {
        send(UIScene.willDeactivateNotification, UIScene.didEnterBackgroundNotification, to: app)
        send(UIScene.willEnterForegroundNotification, UIScene.didActivateNotification, to: app)
    }

    @Test
    func nothingExistsBeforeTheFirstUnlock() async throws {
        try bench.setPin()
        let keeper = bench.start()
        let app = try show(keeper)
        defer { app.close() }
        let curtain = try await curtain(of: keeper, over: app)

        try await wait { curtain.isKeyWindow }
        try await Task.sleep(for: .milliseconds(300))
        #expect(record.starts == 0)
        #expect(!curtain.isHidden && curtain.alpha == 1 && app.window.alpha == 0)

        #expect(!keeper.open(with: "1379"))
        #expect(!curtain.isHidden)
        #expect(keeper.open(with: LockBench.pin))
        #expect(app.window.alpha == 1 && app.window.isKeyWindow)
        try await wait { curtain.isHidden && record.starts == 1 }
    }

    @Test
    func aSheetWithItsTextIsBehindTheLock() async throws {
        try bench.setPin(minutes: 0)
        let keeper = bench.start()
        let app = try show(keeper)
        defer { app.close() }
        let curtain = try await curtain(of: keeper, over: app)
        #expect(keeper.open(with: LockBench.pin))
        try await wait { curtain.isHidden && record.starts == 1 }
        try await presentSheet(in: app)
        let field = try #require(app.fields.first)
        try await wait { field.becomeFirstResponder() && field.isFirstResponder }
        field.insertText(" more")

        leaveAndComeBack(app)

        #expect(keeper.lock.isLocked)
        #expect(!curtain.isHidden && curtain.alpha == 1 && curtain.isKeyWindow)
        #expect(app.window.windowLevel < curtain.windowLevel)
        // A field below asks for the keyboard, as a form does when it comes back.
        app.window.makeKey()
        field.becomeFirstResponder()
        #expect(curtain.isKeyWindow)
        #expect(app.window.accessibilityElementsHidden && !app.window.isUserInteractionEnabled)

        #expect(keeper.open(with: LockBench.pin))
        try await wait { curtain.isHidden }
        #expect(app.window.isKeyWindow)
        #expect(field.isFirstResponder)
        #expect(field.window === app.window)
        #expect(record.text == "typed more" && record.starts == 1 && record.isSheetOpen)
        #expect(!app.window.accessibilityElementsHidden && app.window.isUserInteractionEnabled)
    }

    @Test
    func theCoverIsThereWhileTheAppIsNotInFront() async throws {
        try bench.setPin(minutes: 1, usesBiometrics: false)
        let keeper = bench.start()
        let app = try show(keeper)
        defer { app.close() }
        let curtain = try await curtain(of: keeper, over: app)
        #expect(keeper.open(with: LockBench.pin))
        try await wait { curtain.isHidden }

        send(UIScene.willDeactivateNotification, to: app)
        #expect(!curtain.isHidden && curtain.alpha == 1)
        #expect(!keeper.lock.isLocked)
        #expect(curtain.isKeyWindow, "The keyboard stays over the cover")
        send(UIScene.didActivateNotification, to: app)
        try await wait { curtain.isHidden }
        #expect(app.window.isKeyWindow)

        leaveAndComeBack(app)
        #expect(!keeper.lock.isLocked, "The minute is not over")
        try await wait { curtain.isHidden }

        // Without a lock there is no cover.
        try keeper.remove()
        send(UIScene.willDeactivateNotification, UIScene.didEnterBackgroundNotification, to: app)
        #expect(curtain.isHidden)
        send(UIScene.willEnterForegroundNotification, UIScene.didActivateNotification, to: app)
    }

    /// The system can throw the windows of an app away that is in the background.
    @Test
    func aNewWindowOfAnOpenAppIsLockedFromTheStart() async throws {
        try bench.setPin()
        let keeper = bench.start()
        #expect(keeper.open(with: LockBench.pin))
        keeper.leave()
        bench.pass(.seconds(60))

        let app = try show(keeper)
        defer { app.close() }
        let curtain = try await curtain(of: keeper, over: app)

        #expect(keeper.lock.isLocked)
        #expect(!curtain.isHidden && curtain.alpha == 1 && app.window.alpha == 0)
    }

    /// The prompt makes the app inactive, too.
    @Test
    func thePromptOfTheSystemGetsNoCover() async throws {
        try bench.setPin(minutes: 0)
        let keeper = bench.start()
        let app = try show(keeper)
        defer { app.close() }
        let curtain = try await curtain(of: keeper, over: app)
        #expect(keeper.open(with: LockBench.pin))
        try await wait { curtain.isHidden }

        bench.biometrics.set(.match, isHeld: true)
        let turning = Task { try await keeper.turnOnBiometrics() }
        try await wait { keeper.isAsking }
        send(UIScene.willDeactivateNotification, to: app)
        #expect(curtain.isHidden)
        // The person goes to another app instead.
        send(UIScene.didEnterBackgroundNotification, to: app)
        #expect(!curtain.isHidden)
        bench.biometrics.set(.noMatch)
        #expect(try await turning.value == .noMatch)
        send(UIScene.willEnterForegroundNotification, UIScene.didActivateNotification, to: app)
        #expect(keeper.lock.isLocked)
    }

    @Test
    func aSignOutOnTheLockScreenBeginsAnew() async throws {
        try bench.setPin(minutes: 0)
        let keeper = bench.start()
        let app = try show(keeper)
        defer { app.close() }
        // The curtain installs the scene observers. The first unlock can otherwise
        // run before the window is attached and miss both background notifications.
        let curtain = try await curtain(of: keeper, over: app)
        #expect(keeper.open(with: LockBench.pin))
        try await wait { curtain.isHidden && record.starts == 1 }
        try await presentSheet(in: app)
        leaveAndComeBack(app)
        try #require(keeper.lock.isLocked && !curtain.isHidden)

        try keeper.remove()
        #expect(keeper.lock.isLocked)
        keeper.beginAnew()

        try await wait { record.starts == 2 }
        #expect(!keeper.lock.isLocked)
    }
}
