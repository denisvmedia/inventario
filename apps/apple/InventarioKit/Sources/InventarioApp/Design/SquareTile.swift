import SwiftUI

/// A tile of a wide window: a square with a picture, and a caption at its lower edge. Items, places and files all look
/// like this.
///
/// A caption that is too high for the square, as with large text, makes the tile higher, so that the picture always has
/// its share.
struct SquareTile<Picture: View, Caption: View>: View {
    @ViewBuilder let picture: Picture
    @ViewBuilder let caption: Caption

    var body: some View {
        Square {
            picture.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            VStack(alignment: .leading, spacing: 2) { caption }
                .padding(.horizontal, 14)
                .padding(.vertical, TileCorner.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.brandSurface)
        .clipShape(.rect(cornerRadius: TileCorner.radius))
    }
}

enum TileCorner {
    static let radius: CGFloat = 18
    /// Above and below the caption.
    static let margin: CGFloat = 10
}

/// Puts the second view below the first one, and gives the first one the rest of the square.
private struct Square: Layout {
    /// The least height of the picture, as a part of the width.
    private static let share: CGFloat = 0.5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 240
        guard subviews.count == 2, width.isFinite else { return CGSize(width: 240, height: 240) }
        return CGSize(width: width, height: max(width, caption(of: subviews, width) + Self.share * width))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let caption = caption(of: subviews, bounds.width)
        subviews[0].place(
            at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height - caption)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX, y: bounds.maxY - caption),
            proposal: ProposedViewSize(width: bounds.width, height: caption)
        )
    }

    private func caption(of subviews: Subviews, _ width: CGFloat) -> CGFloat {
        subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
    }
}

/// The whole name in a caption. About four lines fit before the tile gets higher than a square.
struct TileName: View {
    let name: String

    var body: some View {
        Text(verbatim: name)
            .font(.headline)
            .foregroundStyle(Color.primary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
