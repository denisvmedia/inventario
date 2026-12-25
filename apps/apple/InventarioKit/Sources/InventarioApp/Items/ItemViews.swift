import InventarioCore
import SwiftUI

/// The words for something that needs attention.
struct MarkLabel: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let mark: ItemMark
    /// Whether it lies on a picture.
    var isOnCover = false

    var body: some View {
        let lines = typeSize.isAccessibilitySize ? 2 : 1
        Text(mark.text)
            .font(.caption.weight(.semibold))
            .lineLimit(lines)
            .minimumScaleFactor(0.8)
            .foregroundStyle(mark.isWarning ? .brandDanger : .accentColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                isOnCover ? Color.brandSurface : Color.brandBackground,
                in: .rect(cornerRadius: lines == 1 ? 100 : 14)
            )
    }
}

/// An item in a list with one column.
struct ItemRow: View {
    static let height: CGFloat = 72

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.covers) private var covers
    let look: ItemLook

    var body: some View {
        HStack(spacing: 14) {
            CoverImage(look.cover, size: .row, symbol: look.symbol)
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 13))
                .coverSource(of: look.id, in: covers)
            VStack(alignment: .leading, spacing: 2) {
                line(
                    Text(verbatim: look.name).lineLimit(typeSize.isAccessibilitySize ? 4 : 2),
                    mark: look.marks.count > 1 ? look.marks[0] : nil
                )
                if !detail.isEmpty || !look.marks.isEmpty {
                    line(
                        Text(verbatim: detail)
                            .font(.subheadline)
                            .foregroundStyle(.brandMuted)
                            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                            // The asset ID at the end stays.
                            .truncationMode(.middle),
                        mark: look.marks.count > 1 ? look.marks[1] : look.marks.first
                    )
                }
                if typeSize.isAccessibilitySize {
                    ForEach(look.marks.prefix(2), id: \.self) { MarkLabel(mark: $0) }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: look.spoken))
        .counted(look.id)
    }

    private var detail: String {
        [look.place ?? "", look.assetID].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The marks are at the end of the lines, one in each. A single one is next to the place, because the name needs
    /// its room more. Large text has the whole line.
    private func line(_ text: some View, mark: ItemMark?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            text.frame(maxWidth: .infinity, alignment: .leading)
            if let mark, !typeSize.isAccessibilitySize { MarkLabel(mark: mark).fixedSize() }
        }
    }
}

/// An item on a wide window: a large picture next to everything that a row says, and the value.
struct ItemCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.covers) private var covers
    let look: ItemLook
    let size: CardSize

    var body: some View {
        HStack(spacing: 0) {
            CoverImage(look.cover, size: .tile, symbol: look.symbol)
                .coverSource(of: look.id, in: covers)
                .overlay(alignment: .bottomLeading) {
                    if !typeSize.isAccessibilitySize { marks(.leading).padding(6) }
                }
                .frame(width: size.photo)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: look.name).font(.headline).lineLimit(size.isLow ? 1 : 2)
                HStack(alignment: .bottom, spacing: 8) {
                    facts
                    // The picture is too narrow for them in large text.
                    if typeSize.isAccessibilitySize { marks(.trailing) }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: size.height)
        .background(Color.brandSurface)
        .clipShape(.rect(cornerRadius: 18))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: look.spoken))
        .counted(look.id)
    }

    /// The value is at the lower edge.
    private var facts: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let place = look.place {
                Text(verbatim: place).font(.subheadline).foregroundStyle(.brandMuted)
            }
            if !look.assetID.isEmpty {
                Text(verbatim: look.assetID).font(.footnote).foregroundStyle(.brandMuted)
            }
            Spacer(minLength: 0)
            if let value = look.value { Text(verbatim: value).font(.subheadline.weight(.semibold)) }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func marks(_ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 4) {
            ForEach(look.marks.prefix(2), id: \.self) { MarkLabel(mark: $0, isOnCover: side == .leading) }
        }
    }
}

/// The size of the cards for a text size and the height of the window.
nonisolated struct CardSize: Equatable {
    let isLow: Bool
    let photo: CGFloat
    let height: CGFloat
    /// The least width of a card.
    let width: CGFloat

    init(_ layout: FrameLayout, scale: CGFloat) {
        isLow = layout.isLow
        photo = layout.isLow ? 116 : layout.isLargeText ? 156 : 132
        height = layout.isLow ? max(22 + 78 * scale, 104) : max(22 + 104 * scale, 132)
        width = layout.isLow ? 300 : layout.isLargeText ? 440 : 320
    }
}

/// An item as a picture with its name. All tiles have the same height, with a mark and without one.
struct ItemTile: View {
    @Environment(\.covers) private var covers
    let look: ItemLook

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { CoverImage(look.cover, size: .tile, symbol: look.symbol) }
                .clipShape(.rect(cornerRadius: 14))
                .coverSource(of: look.id, in: covers)
                .overlay(alignment: .bottomLeading) {
                    if let mark = look.marks.first { MarkLabel(mark: mark, isOnCover: true).padding(6) }
                }
            Text(verbatim: look.name)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 4)
                .padding(.top, 6)
            Text(verbatim: look.place ?? look.assetID)
                .font(.footnote)
                .foregroundStyle(.brandMuted)
                .padding(.horizontal, 4)
        }
        .lineLimit(1)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(look.isOpen ? Color.accentColor.opacity(0.15) : .clear, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: look.spoken))
        .counted(look.id)
    }
}

/// Shows that the finger is on an item, and remembers where the item was.
struct ItemButtonStyle: ButtonStyle {
    let sight: ListSight
    let item: ListedItem.ID
    var corner: CGFloat = 0

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .overlay {
                if configuration.isPressed {
                    GeometryReader { place in
                        Color.primary.opacity(0.08)
                            .onAppear { sight.pressed = (item, place.frame(in: .scrollView).minY) }
                    }
                    .clipShape(.rect(cornerRadius: corner))
                    .allowsHitTesting(false)
                }
            }
    }
}

// MARK: - The way to the page of an item

extension EnvironmentValues {
    /// Where the covers of a list are, for a page that opens out of one.
    @Entry var covers: Namespace.ID?
}

extension View {
    /// The page of the item opens out of this cover.
    @ViewBuilder fileprivate func coverSource(of item: ListedItem.ID, in covers: Namespace.ID?) -> some View {
        if let covers { matchedTransitionSource(id: item, in: covers) } else { self }
    }
}

// MARK: - Counting

/// How often the row, card or tile of each item has been drawn. Only the tests read it.
enum DrawnItems {
    #if DEBUG
    static var counts: [ListedItem.ID: Int] = [:]
    #endif
}

extension View {
    fileprivate func counted(_ item: ListedItem.ID) -> Self {
        #if DEBUG
        DrawnItems.counts[item, default: 0] += 1
        #endif
        return self
    }
}
