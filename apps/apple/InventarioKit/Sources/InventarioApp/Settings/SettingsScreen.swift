import SwiftUI

/// The settings of the inventory, the account and the app.
struct SettingsScreen: View {
    @Environment(\.open) private var open
    @Environment(Home.self) private var home
    @State private var form: InventoryForm?

    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(.Shell.settings), symbol: "gearshape",
            "Here you will find the settings of the inventory, of your account and of the app. These work already:",
            capability: "settings.root"
        ) {
            Section { InventoryFormButtons(form: $form) }
            Section {
                Button(.About.aboutAndLicenses) { open(.about) }.accessibilityIdentifier("about")
                ChangeServerButton()
                SignOutButton()
            } header: {
                PersonHeader(account: home.account)
            }
        }
        .inventoryForms($form, home: home)
    }
}
