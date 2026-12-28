import InventarioCore
import SwiftUI

extension EnvironmentValues {
    /// Whether the lock is in front of the app. The camera rests then.
    @Entry var isLocked = false
}

/// Puts the lock in front of an app. `content` does not exist before the first unlock, so nothing loads until then.
public struct LockGate<Content: View>: View {
    @State private var window = Once<LockWindow>()
    private let keeper: LockKeeper
    private let connections: Connections
    private let countUnsent: () async -> Int
    private let content: () -> Content

    /// `countUnsent` tells how many files would be lost at a sign-out.
    public init(
        _ keeper: LockKeeper, connections: Connections, countUnsent: @escaping () async -> Int = { 0 },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.keeper = keeper
        self.connections = connections
        self.countUnsent = countUnsent
        self.content = content
    }

    public var body: some View {
        ZStack {
            if keeper.hasOpened { content().id(keeper.beginnings) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .pageBackground()
        .environment(keeper)
        .environment(\.isLocked, keeper.lock.isLocked)
        .sensoryFeedback(.success, trigger: keeper.proofs)
        .background {
            WindowReader { app in
                guard let scene = app.windowScene else { return }
                _ = window.value {
                    LockWindow(over: app, in: scene, keeper: keeper, exit: exit)
                }
            }
        }
        .task {
            // The lock belongs to the person who has signed in.
            await connections.whenForgotten { [keeper] in await keeper.forget() }
        }
    }

    private var exit: LockExit {
        LockExit(signOut: { [connections] in try await connections.signOutFromOutside() }, countUnsent: countUnsent)
    }
}

extension LockKeeper {
    /// What the device cannot delete now asks for the PIN at the next start, and "Forgot PIN?" tries it again.
    fileprivate func forget() { try? remove() }
}

/// Finds the window that a view is in.
private struct WindowReader: UIViewRepresentable {
    let found: (UIWindow) -> Void

    func makeUIView(context: Context) -> ReaderView { ReaderView(found) }

    func updateUIView(_ view: ReaderView, context: Context) {}

    final class ReaderView: UIView {
        private let found: (UIWindow) -> Void

        init(_ found: @escaping (UIWindow) -> Void) {
            self.found = found
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { found(window) }
        }
    }
}
