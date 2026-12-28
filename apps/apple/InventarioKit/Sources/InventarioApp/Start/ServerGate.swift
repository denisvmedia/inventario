import InventarioCore
import SwiftUI

/// Opens the screen that asks for another server.
public nonisolated struct ChangeServerAction: Sendable {
    let present: @MainActor @Sendable () -> Void

    @MainActor
    public func callAsFunction() {
        present()
    }
}

extension EnvironmentValues {
    /// Lets the person choose another server. The present one and its session stay until the person has confirmed.
    @Entry public internal(set) var changeServer = ChangeServerAction {}
    /// Whether the server screen or a sheet is in front of the view. A field that gets the focus behind it does not
    /// keep it, or takes the keyboard away from there.
    @Entry var isCovered = false
}

/// Shows what the person needs before the app can do its work: the server, then the sign-in, then `root`.
public struct ServerGate<SignIn: View, Root: View>: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLocked) private var isLocked
    @State private var model: GateModel
    @State private var isChangingServer = false
    @State private var isCovered = false
    private let connections: Connections
    private let texts: ServerTexts
    private let hasArtwork: Bool
    private let signIn: (Connections.Active) -> SignIn
    private let root: (Connections.Active, Account) -> Root

    /// The views get a new identity with each server, and `root` also with each account. So nothing of one person is
    /// left on the screen of another.
    public init(
        _ connections: Connections, texts: ServerTexts, hasArtwork: Bool = false,
        @ViewBuilder signIn: @escaping (Connections.Active) -> SignIn,
        @ViewBuilder root: @escaping (Connections.Active, Account) -> Root
    ) {
        self.connections = connections
        _model = State(initialValue: GateModel(connections))
        self.texts = texts
        self.hasArtwork = hasArtwork
        self.signIn = signIn
        self.root = root
    }

    public var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .pageBackground()
            .environment(\.changeServer, ChangeServerAction { (isChangingServer, isCovered) = (true, true) })
            .environment(\.isCovered, isCovered || isLocked)
            .fullScreenCover(isPresented: $isChangingServer) {
                isCovered = false
            } content: {
                serverScreen(current: endpoint) { isChangingServer = false }
            }
            .task(model.follow)
            .onChange(of: scenePhase) {
                switch scenePhase {
                case .active: if model.stage == .unreadable { Task { await model.restore() } }
                case .background: finishInBackground()
                default: break
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch model.stage {
        case .starting: Color.clear
        case .unreadable: UnreadableScreen(retry: model.restore, startOver: model.startOver)
        case .noServer: serverScreen(current: nil)
        case .ready(let active):
            if let account = active.account {
                root(active, account).id([active.scope, account.id])
            } else {
                signIn(active).id(active.scope)
            }
        }
    }

    private func serverScreen(current: Endpoint?, close: @escaping () -> Void = {}) -> some View {
        ServerScreen(
            ServerModel(current: current, connections: connections), texts: texts,
            hasArtwork: hasArtwork && current == nil, close: close
        )
    }

    private var endpoint: Endpoint? {
        if case .ready(let active) = model.stage { active.connection.endpoint } else { nil }
    }

    /// The system suspends the app soon after it leaves the screen. A sign-in or a renewal of the session that is under
    /// way gets the time to end, because without its answer the person would have to sign in again.
    private func finishInBackground() {
        let time = BackgroundTime()
        Task {
            await connections.settled()
            time.end()
        }
    }
}

/// Keeps the app running after it has left the screen, until `end` or until the system takes the time back.
final class BackgroundTime {
    private var task = UIBackgroundTaskIdentifier.invalid

    init() {
        task = UIApplication.shared.beginBackgroundTask { [weak self] in self?.end() }
    }

    func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
