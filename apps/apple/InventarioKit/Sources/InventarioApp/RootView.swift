import InventarioCore
import SwiftUI

/// The first view of the inventory app.
public struct RootView: View {
    @State private var banners = Banners()
    @State private var otherAccount = OtherAccount()
    private let connections: Connections
    private let uploads: Uploads

    /// `connections` is the only one of its plane in the process, also with several windows.
    public init(_ connections: Connections) {
        self.connections = connections
        uploads = .ofThisApp(connections)
    }

    public var body: some View {
        ServerGate(connections, texts: .inventory, hasArtwork: true) { active in
            SignInScreen(active, offersAccounts: true)
                .onAppear { banners.bottom = nil }
                .modifier(OtherAccountQuestion(asker: otherAccount))
        } root: { active, account in
            HomeView(active, account: account, connections: connections)
        }
        .environment(banners)
        .environment(uploads)
        .modifier(BannerLayer(banners: banners))
        .chosenTheme()
        .modifier(UploadWork(uploads: uploads))
        .task {
            await connections.askBeforeSignIn { [otherAccount, uploads] in await otherAccount.admits($0, uploads) }
            await Housekeeper(connections, folders: .ofThisApp).run { [uploads] kept in
                await uploads.keepOnly(kept)
            } lost: { count in
                await banners.show(.Shell.unsentFilesLost(count))
            }
        }
    }
}
