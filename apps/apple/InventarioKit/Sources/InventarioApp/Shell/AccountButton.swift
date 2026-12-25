import InventarioCore
import SwiftUI

/// The initials of the person, on the root of every tab. It opens the inventories. A person with one inventory gets
/// the settings at once.
struct AccountButton: View {
    @Environment(Home.self) private var home
    @Environment(\.open) private var open

    var body: some View {
        Button {
            if home.hasSeveral { home.isChoosing = true } else { open(.settings) }
        } label: {
            InitialsBadge(account: home.account)
                .padding(5)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: "person.crop.circle") }
        .accessibilityIdentifier("account")
    }

    private var label: LocalizedStringResource { home.hasSeveral ? .Shell.inventoriesAndSettings : .Shell.settings }
}

/// The letters of a person in the accent color.
struct InitialsBadge: View {
    let account: Account
    var size: CGFloat = 34

    var body: some View {
        Text(verbatim: account.initials)
            .font(.system(size: size * 0.38, weight: .bold))
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .foregroundStyle(.brandOnAccent)
            .frame(width: size, height: size)
            .background(.tint, in: .circle)
            .accessibilityHidden(true)
    }
}
