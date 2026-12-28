import InventarioCore
import SwiftUI

/// What a row of the Activity tab shows.
struct ActivityLook: Equatable {
    let name: String
    let what: String
    let detail: CareDetail?
    /// The symbol of what happens, next to its words.
    let symbol: String

    init(_ entry: ActivityEntry, today: Day) {
        name = entry.item.name
        switch entry.event {
        case .record(let record):
            if record.kind == .reminders {
                let reminder = String(localized: .Care.reminder)
                what = record.heading.isEmpty ? reminder : "\(reminder), \(record.heading)"
            } else {
                what = record.heading
            }
            symbol = record.kind.symbol
            detail = record.isOpen
                ? record.detail(on: today) : entry.day.map { CareDetail(text: $0.shown, isLate: false) }
        case .warranty(let state):
            what = String(localized: state?.label ?? .Care.warranty)
            symbol = state == .expired ? "xmark.shield" : "checkmark.shield"
            detail = entry.day.map { CareDetail(text: $0.shown, isLate: false) }
        case .other(let title):
            what = title
            symbol = "calendar"
            detail = entry.day.map { CareDetail(text: $0.shown, isLate: false) }
        }
    }

    /// What VoiceOver says.
    var spoken: String { [name, what, detail?.text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") }
}

/// An item and what happens to it. A tap opens the item, and the button ends the record.
struct ActivityRow: View {
    static let height: CGFloat = 80

    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: ActivityEntry
    let look: ActivityLook
    /// The symbol of the type of the item, for one without a picture.
    let itemSymbol: String
    let open: () -> Void
    /// Nil when there is nothing to end, or for a person who may only look.
    let finish: (() -> Void)?

    var body: some View {
        if let finish, let record = entry.record, record.kind.canFinish {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    main
                    FinishButton(record: record, action: finish).padding(.leading, 16).padding(.bottom, 10)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        // The words can take another line for the button to stay at the edge, as long as the
                        // longest of them has its room.
                        main.frame(minWidth: 236, idealWidth: 236, maxWidth: .infinity)
                        FinishButton(record: record, action: finish).padding(.trailing, 16)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        main
                        FinishButton(record: record, action: finish).padding(.leading, 86).padding(.bottom, 10)
                    }
                }
            }
        } else {
            main
        }
    }

    private var main: some View {
        // Beside the picture, large words would break in the middle.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 14))
        return Button(action: open) {
            layout {
                CoverImage(entry.item.cover, size: .row, symbol: itemSymbol)
                    .frame(width: 56, height: 56)
                    .clipShape(.rect(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: look.name).lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: look.symbol).font(.caption).accessibilityHidden(true)
                        Text(verbatim: look.what).lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.brandMuted)
                    if let detail = look.detail { CareDetailLabel(detail: detail).font(.subheadline) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: Self.height)
            .contentShape(.rect)
        }
        .keyboardRow(open: open)
        .buttonStyle(ActivityButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: look.spoken))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .accessibilityIdentifier("activity-entry")
    }
}

private struct ActivityButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.5 : 1)
    }
}
