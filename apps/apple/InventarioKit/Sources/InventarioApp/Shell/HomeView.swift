import InventarioCore
import SwiftUI

/// What a signed-in person sees: the inventory that was open last, or the choice of one.
///
/// It has a new identity for each account and each server, so it starts from nothing for the next person.
public struct HomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var first = Once<Home>()
    @State private var exit: Exit
    private let makeHome: () -> Home
    private let uploads: Uploads
    private let network = NetworkWatch()

    /// `connections` is needed to sign out.
    public init(_ active: Connections.Active, account: Account, connections: Connections) {
        makeHome = { Home(active, account: account, service: active.connection, folders: .ofThisApp) }
        _exit = State(initialValue: Exit { try await connections.signOut(of: active) })
        uploads = .ofThisApp
    }

    public var body: some View {
        @Bindable var home = first.value(makeHome)
        content(of: home)
            .sheet(isPresented: $home.isChoosing) { InventoriesSheet(home: home) }
            .modifier(ExitQuestion(exit: exit, unsent: uploads.unsent))
            .environment(home)
            .environment(exit)
            .environment(uploads)
            .task(id: home.workspace?.version ?? 0) { await home.load() }
            .task { for await _ in network.returns() { home.serverMayBeInReach() } }
            .onChange(of: scenePhase) {
                switch scenePhase {
                case .active: home.serverMayBeInReach()
                case .background: home.keepPlace()
                default: break
                }
            }
    }

    @ViewBuilder private func content(of home: Home) -> some View {
        switch home.stage {
        case .loading:
            ProgressLine()
        case .failed(let failure):
            ChooserScreen(home: home, failure: failure)
        case .choosing:
            ChooserScreen(home: home, failure: nil)
        case .open(let workspace, let navigator):
            InventoryFrame(workspace: workspace, navigator: navigator, uploads: uploads)
                .files(workspace.files)
                .id(workspace.inventory.id)
        }
    }
}

/// Makes a value when a view is on the screen for the first time. SwiftUI makes the struct of a view again and again,
/// and a `Home` that nobody sees would take the saved place away from the one on the screen.
private final class Once<Value> {
    private var value: Value?

    func value(_ make: () -> Value) -> Value {
        if let value { return value }
        let new = make()
        value = new
        return new
    }
}
