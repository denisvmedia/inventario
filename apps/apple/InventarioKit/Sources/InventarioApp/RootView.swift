import InventarioCore
import SwiftUI

/// The first view of the inventory app.
public struct RootView: View {
    @State private var banners = Banners()
    private let connections: Connections

    /// `connections` is the only one of its plane in the process, also with several windows.
    public init(_ connections: Connections) {
        self.connections = connections
    }

    public var body: some View {
        ServerGate(connections, texts: .inventory, hasArtwork: true) { active in
            SignInScreen(active, offersAccounts: true)
                .onAppear { banners.bottom = nil }
        } root: { active, account in
            HomeView(active, account: account, connections: connections)
        }
        .environment(banners)
        .modifier(BannerLayer(banners: banners))
        .chosenTheme()
        .task {
            await Housekeeper(connections, folders: .ofThisApp).run { kept in
                await Uploads.ofThisApp.keepOnly(kept)
            } lost: { count in
                await banners.show(.Shell.unsentFilesLost(count))
            }
        }
    }
}
