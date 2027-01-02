import SwiftUI

extension View {
    /// Keeps the rows of a list in the middle of a wide window, so that the two ends of a row stay close together. The
    /// list still scrolls from edge to edge.
    public func readableRows() -> some View { modifier(ReadableRows()) }
}

/// The width of what a person reads from one end to the other.
nonisolated enum ReadableWidth {
    static let widest: CGFloat = 640
}

private struct ReadableRows: ViewModifier {
    /// Nil stands for the margins of the system.
    @State private var margins: EdgeInsets?

    func body(content: Content) -> some View {
        content
            .contentMargins(.leading, margins?.leading, for: .scrollContent)
            .contentMargins(.trailing, margins?.trailing, for: .scrollContent)
            .onGeometryChange(for: EdgeInsets?.self, of: Self.margins) { margins = $0 }
    }

    /// The margins of a list begin at the edge of the window, also where the safe area does not.
    nonisolated private static func margins(in list: GeometryProxy) -> EdgeInsets? {
        let rest = (list.size.width - ReadableWidth.widest) / 2
        guard rest > 20 else { return nil }
        let safe = list.safeAreaInsets
        return EdgeInsets(top: 0, leading: safe.leading + rest, bottom: 0, trailing: safe.trailing + rest)
    }
}
