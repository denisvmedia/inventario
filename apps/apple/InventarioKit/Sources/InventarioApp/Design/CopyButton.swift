import SwiftUI

/// Puts a text on the clipboard and says that it is there.
public struct CopyButton: View {
    @State private var isCopied = false
    private let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        Button {
            UIPasteboard.general.string = text
            isCopied = true
            LocalizedStringResource.Common.copied.announce()
        } label: {
            // In a form, a label puts its symbol in a column of its own, and large text runs into it.
            HStack(spacing: 6) {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc").accessibilityHidden(true)
                Text(isCopied ? .Common.copied : .Common.copy)
            }
        }
        .onChange(of: text) { isCopied = false }
        .accessibilityIdentifier("copy")
    }
}
