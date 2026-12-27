import InventarioCore
import SwiftUI

/// A card of a page with rows and lines between them.
struct PageSection<Rows: View, Accessory: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let title: LocalizedStringResource?
    private let accessory: Accessory
    private let rows: Rows

    /// `accessory` is at the end of the line with the title, and below it in large text.
    init(
        _ title: LocalizedStringResource?, @ViewBuilder rows: () -> Rows, @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.accessory = accessory()
        self.rows = rows()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                let line = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                line {
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    accessory
                }
                .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 0) {
                Group(subviews: rows) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { Divider().padding(.leading, PageCard.margin) }
                        row
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.brandSurface, in: .rect(cornerRadius: PageCard.corner))
            .clipShape(.rect(cornerRadius: PageCard.corner))
        }
    }
}

extension PageSection where Accessory == EmptyView {
    init(_ title: LocalizedStringResource? = nil, @ViewBuilder rows: () -> Rows) {
        self.init(title, rows: rows) {}
    }
}

/// Sections below each other.
struct PageColumn<Sections: View>: View {
    @ViewBuilder let sections: Sections

    var body: some View {
        VStack(alignment: .leading, spacing: 24) { sections }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Beside another column, a row that appears would take its height from the texts below it.
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The sizes of a row in a `PageSection`.
enum PageCard {
    static let margin: CGFloat = 16
    static let corner: CGFloat = 26
}

extension View {
    /// The space around the content of a row.
    func pageRow() -> some View {
        padding(.horizontal, PageCard.margin)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
    }
}

/// A row that a tap leads somewhere from.
struct PageRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color(.systemFill) : .clear)
    }
}

/// Stands in for the rows of a section until they are there.
struct PageRowsSkeleton: View {
    let count: Int

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { _ in
                HStack {
                    Text(verbatim: "Something")
                    Spacer()
                    Text(verbatim: "Some value")
                }
                .pageRow()
            }
        }
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityRepresentation { ProgressView() }
        .accessibilityIdentifier("loading-part")
    }
}
