import SwiftUI

/// Puts a text on the clipboard and says that it is there.
public struct CopyButton: View {
    @State private var isCopied = false
    private let text: String
    private let isSecret: Bool

    public init(_ text: String) {
        self.text = text
        isSecret = false
    }

    /// The text does not go to the other devices of the person, and it goes away by itself.
    init(secret: String) {
        text = secret
        isSecret = true
    }

    public var body: some View {
        Button {
            if isSecret { UIPasteboard.general.setSecret(text) } else { UIPasteboard.general.string = text }
            isCopied = true
            LocalizedStringResource.Common.copied.announce()
        } label: {
            // In a form, a label puts its symbol in a column of its own, and large text runs into it.
            HStack(spacing: 6) {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc").accessibilityHidden(true)
                Text(isCopied ? .Common.copied : .Common.copy).multilineTextAlignment(.leading)
            }
        }
        .onChange(of: text) { isCopied = false }
        .accessibilityIdentifier("copy")
    }
}
