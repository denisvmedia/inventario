import InventarioCore
import SwiftUI

/// What a signed-in person sees: the inventory that was open last, or the choice of one.
///
/// It has a new identity for each account and each server, so it starts from nothing for the next person.
public struct HomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(Banners.self) private var banners: Banners?
    @State private var first = Once<Home>()
    @State private var firstPerson = Once<Person>()
    @State private var showsInventories = false
    @State private var exit: Exit
    @State private var sidebar = SidebarKeeper.Choice()
    private let account: Account
    private let makeHome: () -> Home
    private let makePerson: () -> Person
    private let uploads: Uploads
    private let network = NetworkWatch()

    /// `connections` is needed to sign out.
    public init(_ active: Connections.Active, account: Account, connections: Connections) {
        self.init(active, account: account, uploads: .ofThisApp(connections)) {
            try await connections.signOut(of: active)
        }
    }

    init(_ active: Connections.Active, account: Account, uploads: Uploads, signOut: @escaping () async throws -> Void) {
        self.account = account
        makeHome = { Home(active, account: account, service: active.connection, folders: active.folders) }
        let owner = DataOwner(scope: active.scope, account: account.id)
        makePerson = {
            Person(active.connection, downloads: CopyDownloads(active.connection) {
                try active.folders.folder("personal-copy", of: owner, in: .cache)
            })
        }
        _exit = State(initialValue: Exit(signOut))
        self.uploads = uploads
    }

    public var body: some View {
        // On a cold start the first tap can set Home.isChoosing without presenting a sheet on iOS 27.
        // Drive the sheet from view state and let Home close it when the inventory changes.
        let home = first.value {
            let home = makeHome()
            home.showInventories = { [sheet = $showsInventories] in sheet.wrappedValue = $0 }
            return home
        }
        let person = firstPerson.value(makePerson)
        content(of: home)
            .sheet(isPresented: $showsInventories) { InventoriesSheet(home: home) }
            .onChange(of: showsInventories) {
                if !showsInventories, home.isChoosing { home.isChoosing = false }
            }
            .modifier(ExitQuestion(exit: exit, unsent: uploads.unsent))
            .environment(home)
            .environment(person)
            .environment(exit)
            .environment(uploads)
            .task(id: home.workspace?.version ?? 0) { await home.load() }
            .task { for await _ in network.returns() { home.serverMayBeInReach() } }
            .task {
                person.downloads.onArrival = { offerCopy(in: home) }
                await person.load()
            }
            // The person has another name, on this device or on another one.
            .onChange(of: account) { home.rename(account) }
            .onChange(of: scenePhase) {
                switch scenePhase {
                case .active: home.serverMayBeInReach()
                case .background: home.keepPlace()
                default: break
                }
            }
    }

    /// The person has left the page that has asked for the archive.
    private func offerCopy(in home: Home) {
        banners?.show(.Account.copyDownloaded, action: Banners.Action(title: .Common.save) {
            withAnimation { home.openCopies() }
        })
    }

    @ViewBuilder private func content(of home: Home) -> some View {
        switch home.stage {
        case .loading:
            ProgressLine()
        case .choosing:
            ChooserScreen(home: home)
        case .open(let workspace, let navigator):
            InventoryFrame(workspace: workspace, navigator: navigator, uploads: uploads, sidebar: sidebar)
                .files(workspace.files)
                .id(workspace.inventory.id)
        }
    }
}

/// Makes a value when a view is on the screen for the first time. SwiftUI makes the struct of a view again and again,
/// and a `Home` that nobody sees would take the saved place away from the one on the screen.
final class Once<Value> {
    private var value: Value?

    func value(_ make: () -> Value) -> Value {
        if let value { return value }
        let new = make()
        value = new
        return new
    }
}
