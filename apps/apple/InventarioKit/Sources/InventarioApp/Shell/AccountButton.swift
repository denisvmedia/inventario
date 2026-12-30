import InventarioCore
import SwiftUI

/// The photo or the initials of the person, on the root of every tab. It opens the inventories. A person with one
/// inventory gets the settings at once.
struct AccountButton: View {
    @Environment(Home.self) private var home
    @Environment(Person.self) private var person: Person?

    var body: some View {
        Button {
            if home.hasSeveral { home.isChoosing = true } else { withAnimation { home.openSettings() } }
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

    private var label: LocalizedStringResource { home.hasSeveral ? .Shell.inventoriesAndSettings : .Shell.settings }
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
