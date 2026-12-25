import InventarioCore
import SwiftUI

/// Stands in for the picture of a person. The name is next to it, so VoiceOver skips it.
public struct InitialsCircle: View {
    private let account: Account

    public init(_ account: Account) {
        self.account = account
    }

    public var body: some View {
        Text(verbatim: account.initials)
            .font(.title2.weight(.semibold))
            // The circle does not grow with the text.
            .dynamicTypeSize(.large)
            .foregroundStyle(.brandOnAccent)
            .frame(width: 56, height: 56)
            .background(.tint, in: .circle)
            .accessibilityHidden(true)
    }
}
