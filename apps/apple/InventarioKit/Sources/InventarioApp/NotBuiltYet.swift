import SwiftUI

/// Stands in for a screen that another issue builds. Its text is not translated.
public struct NotBuiltYet: View {
    private let title: String

    public init(_ title: String) {
        self.title = title
    }

    public var body: some View {
        ContentUnavailableView {
            Text(verbatim: title)
        } description: {
            Text(verbatim: "Not built yet")
        }
    }
}
