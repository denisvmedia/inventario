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

/// One button for each kind of record. They share the width of the page. When their names need more, they take two
/// rows, and in large text they move to the side.
private struct CareButtons: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 60
    @State private var room: CGFloat = 0
    @State private var regular = CGSize.zero
    @State private var compact = CGSize.zero
    let isReady: Bool
    /// An item that is lent out or in service can neither be lent nor sent to service.
    let isAway: Bool
    let add: (CareKind) -> Void

    var body: some View {
        // Keep the live buttons in one scroll view when the captions grow. Measure both
        // layouts with every action so the height stays the same when two become unavailable.
        let narrow = regular.width > room && compact.width <= room
        let kinds = CareKind.allCases.filter { !isAway || !$0.isAbsence }
        Group {
            if regular.width > room, !narrow, !typeSize.isAccessibilitySize {
                FilledRows(spacing: 8) { buttons(of: kinds) }
                    .modifier(Arrival(isReady: isReady))
            } else {
                ScrollView(.horizontal) {
                    row(of: kinds, isNarrow: narrow)
                        .frame(minWidth: room)
                        .padding(.horizontal, BarSize.margin)
                        .modifier(Arrival(isReady: isReady))
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .padding(.horizontal, -BarSize.margin)
                .frame(height: max(height, narrow ? compact.height : regular.height))
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { room = $0 }
        .background {
            ZStack {
                row(of: CareKind.allCases)
                    .onGeometryChange(for: CGSize.self, of: \.size) { regular = $0 }
                row(of: CareKind.allCases, isNarrow: true)
                    .onGeometryChange(for: CGSize.self, of: \.size) { compact = $0 }
            }
            .fixedSize()
            .hidden()
        }
    }

    /// A narrow one has each word of a name on a line of its own.
    private func row(of kinds: [CareKind], isNarrow: Bool = false) -> some View {
        HStack(spacing: isNarrow ? 6 : 8) { buttons(of: kinds, isNarrow: isNarrow) }
    }

    private func buttons(of kinds: [CareKind], isNarrow: Bool = false) -> some View {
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

    /// The buttons keep their room until it is known which ones make sense.
    private struct Arrival: ViewModifier {
        let isReady: Bool

        func body(content: Content) -> some View {
            content
                .opacity(isReady ? 1 : 0)
                .disabled(!isReady)
                .accessibilityHidden(!isReady)
                .animation(.default, value: isReady)
        }
    }
}

/// Views in as few rows as they need, and each row as wide as the whole.
struct FilledRows: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = width(for: proposal, subviews)
        let rows = rows(of: subviews, in: width)
        return CGSize(
            width: width, height: height(of: subviews) * CGFloat(rows.count) + spacing * CGFloat(max(rows.count - 1, 0))
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let height = height(of: subviews)
        for (number, row) in rows(of: subviews, in: bounds.width).enumerated() {
            let width = (bounds.width - spacing * CGFloat(row.count - 1)) / CGFloat(row.count)
            for (column, index) in row.enumerated() {
                subviews[index].place(
                    at: CGPoint(
                        x: bounds.minX + CGFloat(column) * (width + spacing),
                        y: bounds.minY + CGFloat(number) * (height + spacing)
                    ), proposal: ProposedViewSize(width: width, height: height)
                )
            }
        }
    }

    /// SwiftUI also asks for the size in an unknown and in an endless width. Then all views are in one row.
    private func width(for proposal: ProposedViewSize, _ subviews: Subviews) -> CGFloat {
        if let width = proposal.width, width.isFinite { return max(width, 0) }
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return CGFloat(subviews.count) * (widest + spacing) - spacing
    }

    private func height(of subviews: Subviews) -> CGFloat {
        subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
    }

    /// The rows are about equally long, and the first ones get what is left over.
    private func rows(of subviews: Subviews, in width: CGFloat) -> [Range<Int>] {
        guard !subviews.isEmpty else { return [] }
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        // The width can be any number, and a very large one does not fit into an integer.
        let fitting = (width + spacing) / max(widest + spacing, 1)
        let most = Int(min(max(fitting, 1), CGFloat(subviews.count)))
        let count = (subviews.count - 1) / most + 1
        var start = 0
        return (0..<count).map { row in
            let size = subviews.count / count + (row < subviews.count % count ? 1 : 0)
            defer { start += size }
            return start..<(start + size)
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
                    .accessibilityActions { menu }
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
