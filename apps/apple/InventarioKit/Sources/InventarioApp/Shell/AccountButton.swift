import InventarioCore
import SwiftUI

/// The photo or the initials of the person. It opens the settings. In a narrow window, which has no name of the
/// inventory, a person with several inventories gets the list of them first.
struct AccountButton: View {
    @Environment(Home.self) private var home
    @Environment(Person.self) private var person: Person?
    /// Whether the name of the inventory is in sight and leads to the other ones.
    var isNextToInventory = false

    var body: some View {
        Button {
            if offersInventories { home.isChoosing = true } else { withAnimation { home.openSettings() } }
        } label: {
            InitialsBadge(account: home.account)
                .padding(5)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: home.account.initials), isEnabled: person?.photo == nil)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: "person.crop.circle") }
        .accessibilityIdentifier("account")
    }

    private var offersInventories: Bool { home.hasSeveral && !isNextToInventory }
    private var label: LocalizedStringResource { offersInventories ? .Shell.inventoriesAndSettings : .Shell.settings }
}

/// The name of the open inventory, at the same place on every page of a wide window. It leads to the other ones.
struct InventoryButton: View {
    @Environment(Home.self) private var home

    var body: some View {
        if let inventory = home.workspace?.inventory {
            Button { home.isChoosing = true } label: {
                // Long tabs leave little room, and then the name takes two smaller lines.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        if !inventory.icon.isBlank { Text(verbatim: inventory.icon).accessibilityHidden(true) }
                        Text(verbatim: inventory.name).lineLimit(1)
                        chevron
                    }
                    .font(.title2.bold())
                    HStack(spacing: 4) {
                        Text(verbatim: inventory.name)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                            .multilineTextAlignment(.leading)
                        chevron
                    }
                    .font(.subheadline.bold())
                }
                .foregroundStyle(Color.primary)
                .frame(minHeight: BarSize.button, maxHeight: BarSize.button)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityLabel(Text(.Shell.openInventory(inventory.name)))
            .accessibilityShowsLargeContentViewer { Text(verbatim: inventory.name) }
            .accessibilityIdentifier("open-inventory")
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.down")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.brandMuted)
            .accessibilityHidden(true)
    }
}

/// The photo of the signed-in person, or their letters in the accent color.
public struct InitialsBadge: View {
    @Environment(Person.self) private var person: Person?
    private let account: Account
    private let size: CGFloat

    public init(account: Account, size: CGFloat = 34) {
        self.account = account
        self.size = size
    }

    public var body: some View {
        picture
            .frame(width: size, height: size)
            .background(.tint, in: .circle)
            .clipShape(.circle)
            .accessibilityHidden(true)
    }

    private var initialsFont: Font {
        switch size {
        case ..<40: .footnote
        case ..<50: .subheadline
        case ..<80: .title3
        default: .largeTitle
        }
    }

    @ViewBuilder private var picture: some View {
        if let photo = person?.photo {
            Image(decorative: photo, scale: 1).resizable().scaledToFill()
        } else {
            Text(verbatim: account.initials)
                .font(initialsFont.bold())
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(.brandOnAccent)
        }
    }
}
