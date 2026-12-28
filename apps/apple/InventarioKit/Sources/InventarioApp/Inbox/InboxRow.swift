import InventarioCore
import SwiftUI

/// What a row of the Inbox shows.
struct InboxLook: Equatable {
    let name: String
    let detail: String
    let symbol: String

    /// `typeSymbol` is the symbol of the type of an item.
    init(_ entry: InboxEntry, typeSymbol: String) {
        let kind = switch entry.kind {
        case .draft: String(localized: .Inbox.inboxDraft)
        case .scan: String(localized: .Inbox.inboxBatch)
        case .item, nil: String(localized: .Inbox.inboxReviewItem)
        }
        if entry.kind == .scan, entry.title.isEmpty {
            // The server has no name for scanned files. The moment tells several of them apart.
            name = kind
            detail = entry.changed?.moment ?? ""
        } else {
            name = entry.title.isEmpty ? String(localized: .Inbox.untitledDraft) : entry.title
            detail = kind
        }
        symbol = switch entry.kind {
        case .scan: "doc.text.viewfinder"
        case .item where !entry.itemType.isEmpty: typeSymbol
        case .draft, .item, nil: "doc.text"
        }
    }

    /// What VoiceOver says.
    var spoken: String { detail.isEmpty ? name : "\(name), \(detail)" }
}

/// Something that waits for a person. A tap opens it.
struct InboxRow: View {
    static let height: CGFloat = 72

    @Environment(\.dynamicTypeSize) private var typeSize
    let look: InboxLook
    /// Nil for something that the person cannot open.
    let open: (() -> Void)?

    var body: some View {
        if let open {
            Button(action: open) { content }
                .keyboardRow(open: open)
                .buttonStyle(QuietPress())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: look.spoken))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { open() }
                .accessibilityIdentifier("inbox-entry")
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: look.spoken))
                .accessibilityIdentifier("inbox-entry")
        }
    }

    private var content: some View {
        // Beside the symbol, large words would break in the middle.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            CoverImage(nil, size: .row, symbol: look.symbol)
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: look.name).lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                if !look.detail.isEmpty {
                    Text(verbatim: look.detail).font(.subheadline).foregroundStyle(.brandMuted)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: Self.height)
        .contentShape(.rect)
    }
}
