import InventarioCore
import SwiftUI

/// What a person can add to an item, and what the item is away for. Both are near the top of its page.
struct CareSummary: View {
    let model: ItemModel
    let status: ItemStatus?
    /// Nil for a person who may only look.
    let acts: CareActs?
    let retry: () -> Void

    var body: some View {
        let absences = model.openCare.filter(\.kind.isAbsence)
        if let acts, status == .inUse {
            // The place is kept while the records load, so that nothing below moves.
            CareButtons(isReady: !model.isWaitingForCare, isAway: !absences.isEmpty) { kind in
                acts.open(.add(kind, pieces: model.item?.count), of: model.id)
            }
        }
        if model.careFailureToShow != nil {
            PageSection { CareFailure(retry: retry) }
        }
        if !absences.isEmpty {
            PageSection {
                ForEach(absences) { CareRow(record: $0, item: model.id, acts: acts) }
            }
        }
    }
}

/// The reminders, the maintenance and the supplies of an item.
struct CareSection: View {
    let model: ItemModel
    /// Nil for a person who may only look.
    let acts: CareActs?

    var body: some View {
        let records = model.openCare.filter { !$0.kind.isAbsence }
        if !records.isEmpty {
            PageSection(.Care.care) {
                ForEach(records) { CareRow(record: $0, item: model.id, acts: acts) }
            }
        }
    }
}

private struct CareFailure: View {
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            ErrorText(.Care.trackingUnavailable)
            Button(.Common.retry, action: retry)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("retry")
        }
        .frame(maxWidth: .infinity)
        .padding()
    }
}

/// One button for each kind of record. They share the width of the page, and move to the side when they need more.
private struct CareButtons: View {
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 60
    let isReady: Bool
    /// An item that is lent out or in service can neither be lent nor sent to service.
    let isAway: Bool
    let add: (CareKind) -> Void

    var body: some View {
        // Nothing below moves when some of the buttons go away, because all of them have made the room.
        rows(of: CareKind.allCases)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .overlay {
                rows(of: CareKind.allCases.filter { !isAway || !$0.isAbsence })
                    .opacity(isReady ? 1 : 0)
                    .disabled(!isReady)
                    .accessibilityHidden(!isReady)
                    .animation(.default, value: isReady)
            }
    }

    private func rows(of kinds: [CareKind]) -> some View {
        ViewThatFits(in: .horizontal) {
            row(of: kinds)
            row(of: kinds, isNarrow: true)
            ScrollView(.horizontal) { row(of: kinds).padding(.horizontal, BarSize.margin) }
                .scrollIndicators(.hidden)
                .padding(.horizontal, -BarSize.margin)
        }
    }

    /// A narrow one has each word of a name on a line of its own.
    private func row(of kinds: [CareKind], isNarrow: Bool = false) -> some View {
        HStack(spacing: isNarrow ? 6 : 8) {
            ForEach(kinds, id: \.self) { kind in
                Button {
                    add(kind)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: kind.symbol).font(.title3).foregroundStyle(.tint).frame(height: height * 0.4)
                        let name = String(localized: kind.shortLabel)
                        Text(verbatim: isNarrow ? name.replacing(" ", with: "\n") : name)
                            .font(.caption.weight(.medium))
                            .fixedSize()
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, isNarrow ? 4 : 6)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: height, maxHeight: .infinity)
                }
                .buttonStyle(TileStyle())
                .accessibilityLabel(Text(kind.shortLabel))
                .accessibilityIdentifier("add-\(kind.rawValue)")
            }
        }
    }
}

private struct TileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color(.systemFill) : .brandSurface, in: .rect(cornerRadius: 18))
            .contentShape(.rect)
    }
}

/// One open record. A tap opens its form, or the shop of a supply. The button does what is needed most often.
struct CareRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openWeb) private var openWeb
    let record: CareRecord
    let item: Item.ID
    let acts: CareActs?
    var today = Day.today()

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            if let open {
                Button(action: open) { label }
                    .buttonStyle(PageRowStyle())
                    .contextMenu { menu }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("care-\(record.kind.rawValue)")
            } else {
                label
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("care-\(record.kind.rawValue)")
            }
            if let acts { button(acts) }
        }
    }

    private var open: (() -> Void)? {
        if record.kind == .supplies { return { openWeb(WebAddress(record.fields.link)) } }
        return acts.map { acts in { acts.open(.edit(record), of: item) } }
    }

    private var label: some View {
        HStack(spacing: 14) {
            // Large words need the whole width.
            if !typeSize.isAccessibilitySize {
                Image(systemName: record.kind.symbol)
                    .foregroundStyle(.tint)
                    .frame(width: 44, height: 44)
                    .background(.fill.tertiary, in: .rect(cornerRadius: 10))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: record.heading).lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                if let detail = record.detail(on: today) { CareDetailLabel(detail: detail).font(.subheadline) }
            }
            .multilineTextAlignment(.leading)
        }
        .pageRow()
    }

    @ViewBuilder private func button(_ acts: CareActs) -> some View {
        if record.kind.canFinish {
            FinishButton(record: record) { acts.open(.finish(record), of: item) }
                .padding(.trailing, PageCard.margin)
                .padding(.leading, typeSize.isAccessibilitySize ? PageCard.margin : 0)
                .padding(.bottom, typeSize.isAccessibilitySize ? 12 : 0)
        } else {
            Button {
                acts.open(.edit(record), of: item)
            } label: {
                Label(record.kind.editLabel, systemImage: "pencil")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.brandMuted)
                    .frame(width: 52, height: 52)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("edit-\(record.kind.rawValue)")
        }
    }

    @ViewBuilder private var menu: some View {
        if let acts {
            if let labels = record.kind.finishLabels {
                Button(labels.button, systemImage: "checkmark") { acts.open(.finish(record), of: item) }
            }
            Button(record.kind.editLabel, systemImage: "pencil") { acts.open(.edit(record), of: item) }
            Section {
                Button(record.kind.deleteLabel, systemImage: "trash", role: .destructive) {
                    acts.unwanted = CareActs.Unwanted(record: record, item: item)
                }
            }
        }
    }
}

/// Ends a record, or says that its maintenance is done for now.
struct FinishButton: View {
    let record: CareRecord
    let action: () -> Void

    var body: some View {
        if let labels = record.kind.finishLabels {
            Button(action: action) {
                Text(labels.button).font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize()
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            // The target of a tap is higher than the button.
            .padding(.vertical, 6)
            .contentShape(.rect)
            .accessibilityIdentifier("finish-\(record.kind.rawValue)")
        }
    }
}
