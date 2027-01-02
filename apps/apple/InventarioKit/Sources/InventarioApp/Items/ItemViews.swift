import InventarioCore
import SwiftUI

/// The words for something that needs attention.
struct MarkLabel: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let mark: ItemMark
    /// Whether it lies on a picture.
    var isOnCover = false
    var expands = false

    var body: some View {
        let lines: Int? = expands ? nil : (typeSize.isAccessibilitySize ? 2 : 1)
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
    @Environment(\.frameLayout) private var layout
    let look: ItemLook

    var body: some View {
        HStack(spacing: 14) {
            CoverImage(look.cover, size: .row, symbol: look.symbol)
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 13))
                .coverSource(of: look.id, in: covers)
            if typeSize.isAccessibilitySize || look.marks.isEmpty {
                marksBelow
            } else {
                ViewThatFits(in: .horizontal) {
                    marksBeside
                    marksBelow
                }
            }
            // A narrow window has no room for it.
            if layout.isWide, !typeSize.isAccessibilitySize, let value = look.value {
                Text(verbatim: value).fontWeight(.semibold).monospacedDigit().fixedSize()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: look.spoken))
    }

    /// The marks are at the end of the lines, one in each. A single one is next to the place, because the name needs
    /// its room more.
    private var marksBeside: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                name.frame(idealWidth: 100).frame(maxWidth: .infinity, alignment: .leading)
                if look.marks.count > 1 { MarkLabel(mark: look.marks[0]).fixedSize() }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                detail.frame(maxWidth: .infinity, alignment: .leading)
                if let mark = look.marks.prefix(2).last { MarkLabel(mark: mark).fixedSize() }
            }
        }
    }

    /// For large text, and for a narrow list next to an item.
    private var marksBelow: some View {
        VStack(alignment: .leading, spacing: 2) {
            name
            if look.place != nil || !look.assetID.isEmpty {
                if look.marks.isEmpty && !typeSize.isAccessibilitySize {
                    detail
                } else {
                    let parts = [look.place ?? "", look.assetID].filter { !$0.isEmpty }
                    Text(verbatim: parts.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.brandMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(look.marks.prefix(2), id: \.self) { MarkLabel(mark: $0, expands: true) }
            if layout.isWide, typeSize.isAccessibilitySize, let value = look.value {
                Text(verbatim: value).fontWeight(.semibold)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var name: some View {
        Text(verbatim: look.name).fixedSize(horizontal: false, vertical: true)
    }

    /// The place gives way to the asset ID, which has to stay complete.
    private var detail: some View {
        let place = look.place ?? ""
        let assetID = place.isEmpty || look.assetID.isEmpty ? look.assetID : " · " + look.assetID
        return HStack(spacing: 0) {
            if !place.isEmpty { Text(verbatim: place).frame(idealWidth: 40, alignment: .leading) }
            if !assetID.isEmpty { Text(verbatim: assetID).layoutPriority(1) }
        }
        .lineLimit(1)
        .font(.subheadline)
        .foregroundStyle(.brandMuted)
    }
}

/// An item on an iPhone on its side: a picture next to everything that a row says, and the value.
struct ItemCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.covers) private var covers
    let look: ItemLook
    let size: CardSize

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: look.name).font(.headline).fixedSize(horizontal: false, vertical: true)
            facts
            // At accessibility sizes there isn't enough room on the picture or beside the facts.
            if typeSize.isAccessibilitySize && !look.marks.isEmpty { marks(onCover: false) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: size.height, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        // The text sets the height. Let the cover fill it without proposing its own height.
        .padding(.leading, size.photo)
        .overlay(alignment: .leading) {
            CoverImage(look.cover, size: .tile, symbol: look.symbol)
                .coverSource(of: look.id, in: covers)
                .frame(width: size.photo)
                .overlay(alignment: .bottomLeading) {
                    if !typeSize.isAccessibilitySize { marks(onCover: true).padding(6) }
                }
        }
        .background(Color.brandSurface)
        .clipShape(.rect(cornerRadius: 18))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: look.spoken))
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func marks(onCover: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(look.marks.prefix(2), id: \.self) {
                MarkLabel(mark: $0, isOnCover: onCover, expands: true)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The size of the cards for a text size.
nonisolated struct CardSize: Equatable {
    let photo: CGFloat = 116
    let height: CGFloat
    /// The least width of a card.
    let width: CGFloat = 300

    init(scale: CGFloat) { height = max(22 + 78 * scale, 104) }
}

/// An item in a wide window.
struct ItemSquare: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.covers) private var covers
    let look: ItemLook

    var body: some View {
        SquareTile {
            CoverImage(look.cover, size: .detail, symbol: look.symbol)
                .overlay(alignment: .topLeading) {
                    if !typeSize.isAccessibilitySize { marks(onCover: true).padding(8) }
                }
        } caption: {
            TileName(name: look.name)
            if typeSize.isAccessibilitySize {
                Text(verbatim: detail)
                value
                marks(onCover: false)
            } else {
                // A long place and a high value do not fit into one line.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: detail).fixedSize().frame(maxWidth: .infinity, alignment: .leading)
                        value.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: detail)
                        value
                    }
                }
                .lineLimit(1)
            }
        }
        .font(.subheadline)
        .foregroundStyle(.brandMuted)
        .coverSource(of: look.id, in: covers)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: look.spoken))
    }

    private var detail: String { look.place ?? look.assetID }

    @ViewBuilder private var value: some View {
        if let value = look.value { Text(verbatim: value).fontWeight(.semibold).foregroundStyle(Color.primary) }
    }

    private func marks(onCover: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(look.marks.prefix(2), id: \.self) { MarkLabel(mark: $0, isOnCover: onCover, expands: !onCover) }
        }
    }
}

/// At large sizes a status can be taller than the picture. Give it its own lines then.
struct ItemTile: View {
    @Environment(\.dynamicTypeSize) private var typeSize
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
                    if !typeSize.isAccessibilitySize, let mark = look.marks.first {
                        MarkLabel(mark: mark, isOnCover: true, expands: true)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(6)
                    }
                }
            Text(verbatim: look.name)
                .font(.subheadline.weight(.medium))
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .padding(.top, 6)
            Text(verbatim: look.place ?? look.assetID)
                .font(.footnote)
                .foregroundStyle(.brandMuted)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
            if typeSize.isAccessibilitySize, let mark = look.marks.first {
                MarkLabel(mark: mark, expands: true).padding(.top, 4)
            }
        }
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: look.spoken))
    }
}

/// Shows that the finger is on an item.
struct ItemButtonStyle: ButtonStyle {
    var corner: CGFloat = 0

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .overlay {
                if configuration.isPressed {
                    Color.primary.opacity(0.08).clipShape(.rect(cornerRadius: corner)).allowsHitTesting(false)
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
    func counted(_ item: ListedItem.ID) -> Self {
        #if DEBUG
        DrawnItems.counts[item, default: 0] += 1
        #endif
        return self
    }
}
