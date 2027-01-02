import SwiftUI

/// The colors of both apps, each for light and dark. The accent color is in the asset catalog of each app, because the
/// system reads it there.
extension ShapeStyle where Self == Color {
    /// The page behind everything. The launch screen has the same color.
    public static var brandBackground: Color { Color(.brandBackground) }
    /// A row or a card on the page.
    public static var brandSurface: Color { Color(.brandSurface) }
    /// Text of less weight, such as the name of a field or a hint. It is readable on both colors above, which the
    /// secondary color of the system is not.
    public static var brandMuted: Color { Color(.brandMuted) }
    /// Text and symbols on the accent color.
    public static var brandOnAccent: Color { Color(.brandOnAccent) }
    /// What went wrong.
    public static var brandDanger: Color { Color(.brandDanger) }
}

extension Font {
    /// The title of a page that has no navigation bar with one.
    public static var pageTitle: Font { .largeTitle.bold() }
    /// The name above a field.
    public static var fieldName: Font { .subheadline }
    /// A hint or an error next to what it is about.
    public static var note: Font { .subheadline }
}

/// A switch in the color of the app. The one of the system is green, whatever the accent color is.
public struct BrandSwitch: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(.accentColor)
    }
}
