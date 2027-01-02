import InventarioCore
import SwiftUI

/// The only location, in one line above its areas.
struct LocationLine: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let look: PlaceLook
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                PlaceIcon(look.icon, size: 22)
                Text(verbatim: [look.name, look.count].compactMap { $0 }.joined(separator: " · "))
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                    .multilineTextAlignment(.leading)
                PlaceChevron()
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(QuietPress())
        .keyboardRow(open: open)
        .accessibilityIdentifier("location")
    }
}

/// A location above the rows of its areas.
struct LocationHeader: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let location: Location
    let look: PlaceLook
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top, spacing: 12) {
                    PlaceIcon(look.icon, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(verbatim: look.name)
                                .font(.title2.bold())
                                .multilineTextAlignment(.leading)
                                .accessibilityAddTraits(.isHeader)
                            PlaceChevron()
                        }
                        if !typeSize.isAccessibilitySize { details }
                    }
                }
                // Give counts and amounts the full row below the icon at large sizes.
                if typeSize.isAccessibilitySize { details }
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(QuietPress())
        .accessibilityElement(children: .combine)
        .keyboardRow(open: open)
        .accessibilityIdentifier("location")
    }

    private var details: some View {
        ForEach(lines, id: \.self) { line in
            Text(verbatim: line)
                .font(.subheadline)
                .foregroundStyle(.brandMuted)
                .multilineTextAlignment(.leading)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        }
    }

    private var lines: [String] {
        var lines: [String] = []
        for line in [location.description, look.whereabouts, look.total] {
            if let line, !line.isBlank, !lines.contains(line) { lines.append(line) }
        }
        return lines
    }
}

/// Areas as large tiles in a wide window.
struct AreaSquares: View {
    @Environment(\.open) private var open
    @Environment(\.frameLayout) private var layout
    let areas: [Area]
    let workspace: Workspace
    let edit: ((PlaceEdit) -> Void)?

    var body: some View {
        let columns = GridSize.columns(layout.tileColumns, gap: GridSize.wideGap, alignment: .top)
        LazyVGrid(columns: columns, spacing: GridSize.wideGap) {
            ForEach(areas) { area in
                AreaSquare(look: PlaceLook(area, in: workspace)) { open(.place(.area, id: area.id)) }
                    .placeMenu(.area, area.id, edit: edit)
            }
        }
    }
}

/// Areas under each other, or as tiles in a wide window.
struct PlaceRows: View {
    @Environment(\.open) private var open
    @Environment(\.frameLayout) private var layout
    let areas: [Area]
    let workspace: Workspace
    let edit: ((PlaceEdit) -> Void)?

    /// The least width of a row.
    private static let least: CGFloat = 340

    var body: some View {
        let columns = Self.columns(layout)
        if layout.isWide {
            AreaSquares(areas: areas, workspace: workspace, edit: edit)
        } else if #unavailable(iOS 27), columns == 1, areas.count <= 10 {
            // When totals arrive, iOS 26 can keep measuring the nested grid indefinitely.
            // Lay out short lists directly. Keep large collections and wide grids lazy.
            VStack(spacing: 0) { rows(columns: 1) }
        } else {
            LazyVGrid(columns: GridSize.columns(columns), spacing: columns == 1 ? 0 : GridSize.gap) {
                rows(columns: columns)
            }
        }
    }

    private func rows(columns: Int) -> some View {
        ForEach(areas) { area in
            let edge = columns == 1 ? RowEdge(isFirst: area == areas.first, isLast: area == areas.last) : .card
            AreaRow(look: PlaceLook(area, in: workspace), edge: edge) { open(.place(.area, id: area.id)) }
                .placeMenu(.area, area.id, edit: edit)
        }
    }

    static func columns(_ layout: FrameLayout) -> Int {
        GridSize.count(in: layout.size.width - 2 * BarSize.margin, of: least * (layout.isLargeText ? 1.4 : 1))
    }

    /// Stands in for the places until they are there.
    static func skeleton(_ layout: FrameLayout) -> some View {
        Group {
            if layout.isWide {
                let columns = GridSize.columns(layout.tileColumns, gap: GridSize.wideGap)
                LazyVGrid(columns: columns, spacing: GridSize.wideGap) {
                    ForEach(0..<(2 * layout.tileColumns), id: \.self) { _ in AreaSquare(look: .placeholder) {} }
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(0..<6, id: \.self) { index in
                        AreaRow(look: .placeholder, edge: RowEdge(isFirst: index == 0, isLast: index == 5)) {}
                    }
                }
            }
        }
        .redacted(reason: .placeholder)
        .disabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityRepresentation { ProgressView() }
        .accessibilityIdentifier("loading")
    }
}

/// Which corners of a card belong to a row.
struct RowEdge: Equatable {
    /// For a row that is a card of its own.
    static let card = RowEdge(isFirst: true, isLast: true, corner: 18)
    let isFirst: Bool
    let isLast: Bool
    var corner = PageCard.corner

    var shape: UnevenRoundedRectangle {
        let (top, bottom) = (isFirst ? corner : 0, isLast ? corner : 0)
        return UnevenRoundedRectangle(
            topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top
        )
    }
}

struct AreaRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let look: PlaceLook
    let edge: RowEdge
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 14) {
                    PlaceIcon(look.icon, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: look.name).lineLimit(typeSize.isAccessibilitySize ? 5 : 2)
                        if !typeSize.isAccessibilitySize { total }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    PlaceChevron()
                }
                if typeSize.isAccessibilitySize { total }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, PageCard.margin)
            .padding(.vertical, 10)
            // The rows next to each other are as high as the highest one.
            .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) {
                if !edge.isLast { Divider().padding(.leading, typeSize.isAccessibilitySize ? PageCard.margin : 66) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(CardPress(shape: edge.shape))
        .keyboardRow(open: open)
        .contentShape(.contextMenuPreview, edge.shape)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("area")
    }

    @ViewBuilder private var total: some View {
        if let total = look.total {
            Text(verbatim: total).font(.subheadline).foregroundStyle(.brandMuted)
        }
    }
}

/// An area with a picture that is large enough to find it without reading.
struct AreaTile: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let look: PlaceLook
    let open: () -> Void

    static func columns(_ layout: FrameLayout) -> [GridItem] {
        let width = layout.size.width - 2 * BarSize.margin
        return GridSize.columns(GridSize.count(in: width, of: layout.isLargeText ? 240 : 150))
    }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                PlaceIcon(look.icon, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: look.name).font(.headline).lineLimit(2)
                    Text(verbatim: look.count ?? " ").font(.subheadline).foregroundStyle(.brandMuted)
                }
                .multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .frame(minHeight: 128)
            .contentShape(.rect)
        }
        .buttonStyle(CardPress(shape: .rect(cornerRadius: 22)))
        .keyboardRow(open: open)
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("area")
    }
}

/// An area in a wide window, in the same square as an item.
struct AreaSquare: View {
    /// The height of the line below the name.
    @ScaledMetric(relativeTo: .subheadline) private var line: CGFloat = 18
    let look: PlaceLook
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            SquareTile {
                Rectangle().fill(.fill.tertiary).overlay { PlaceIcon(look.icon, size: 84) }
            } caption: {
                TileName(name: look.name)
                if let total = look.total {
                    Text(verbatim: total)
                        .font(.subheadline)
                        .foregroundStyle(.brandMuted)
                        .multilineTextAlignment(.leading)
                } else {
                    // The totals come later, and the caption must not grow then.
                    Color.clear.frame(height: line)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: [look.name, look.total].compactMap { $0 }.joined(separator: ", ")))
        }
        .buttonStyle(ItemButtonStyle(corner: TileCorner.radius))
        .keyboardRow(open: open)
        .contentShape(.contextMenuPreview, .rect(cornerRadius: TileCorner.radius))
        .accessibilityIdentifier("area")
    }
}

struct PlaceChevron: View {
    var body: some View {
        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.brandMuted)
            .accessibilityHidden(true)
    }
}

/// A card or a part of one, darker under a finger.
struct CardPress<Card: Shape>: ButtonStyle {
    let shape: Card

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color(.systemFill) : .clear)
            .background(Color.brandSurface)
            .clipShape(shape)
    }
}

/// A line without a card.
struct QuietPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.5 : 1)
    }
}

extension View {
    /// What a person can do with a place without opening it. `areas` are those of a location.
    func placeMenu(
        _ kind: PlaceKind, _ id: String, areas: [Area] = [], edit: ((PlaceEdit) -> Void)?
    ) -> some View {
        modifier(PlaceMenuLayer(kind: kind, id: id, areas: areas, edit: edit))
    }
}

private struct PlaceMenuLayer: ViewModifier {
    @Environment(\.open) private var open
    let kind: PlaceKind
    let id: String
    let areas: [Area]
    let edit: ((PlaceEdit) -> Void)?

    func body(content: Content) -> some View {
        content.contextMenu { actions }.accessibilityActions { actions }
    }

    @ViewBuilder private var actions: some View {
        Button(.Places.showItems, systemImage: "shippingbox") { open(.place(kind, id: id)) }
        if let edit {
            if kind == .location {
                Button(.Places.addArea, systemImage: "plus") { edit(.newArea(location: id)) }
            }
            Button(.Places.edit, systemImage: "pencil") { edit(.place(kind, id)) }
        }
        PrintLabelButton(kind: kind, id: id, areas: areas)
    }
}

/// Prints the label of an area, or those of all areas of a location. A location has no label of its own.
struct PrintLabelButton: View {
    @Environment(\.open) private var open
    let kind: PlaceKind
    let id: String
    let areas: [Area]

    var body: some View {
        if kind == .area {
            Button(.Places.printLabel, systemImage: "qrcode") { open(.labels(.areas([id]))) }
        } else if !areas.isEmpty {
            Button(.Places.printLabels, systemImage: "qrcode") { open(.labels(.areas(areas.map(\.id)))) }
        }
    }
}
