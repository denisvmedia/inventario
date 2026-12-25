import SwiftUI

extension View {
    /// Keeps the rows of a list in the middle of a wide window, so that the two ends of a row stay close together. The
    /// list still scrolls from edge to edge.
    public func readableRows() -> some View { modifier(ReadableRows()) }
}

private struct ReadableRows: ViewModifier {
    nonisolated private static let widest: CGFloat = 640
    /// Nil stands for the margins of the system.
    @State private var margins: EdgeInsets?

    func body(content: Content) -> some View {
        content
            .contentMargins(.leading, margins?.leading, for: .scrollContent)
            .contentMargins(.trailing, margins?.trailing, for: .scrollContent)
            // A large title would stay at the edge of the window, away from the rows.
            .navigationBarTitleDisplayMode(margins == nil ? .automatic : .inline)
            .onGeometryChange(for: EdgeInsets?.self, of: Self.margins) { margins = $0 }
    }

    /// The margins of a list begin at the edge of the window, also where the safe area does not.
    nonisolated private static func margins(in list: GeometryProxy) -> EdgeInsets? {
        let rest = (list.size.width - widest) / 2
        guard rest > 20 else { return nil }
        let safe = list.safeAreaInsets
        return EdgeInsets(top: 0, leading: safe.leading + rest, bottom: 0, trailing: safe.trailing + rest)
    }
}
