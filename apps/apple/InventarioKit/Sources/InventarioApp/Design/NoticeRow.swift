import SwiftUI

/// Something that a person should know before they go on, as a row of a form. It is not an error.
public struct NoticeRow: View {
    private let text: LocalizedStringResource
    private let detail: LocalizedStringResource?

    /// `detail` is a second sentence, such as one with a number in it.
    public init(_ text: LocalizedStringResource, detail: LocalizedStringResource? = nil) {
        self.text = text
        self.detail = detail
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "info.circle.fill").foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 4) {
                Text(text)
                if let detail { Text(detail).foregroundStyle(.brandMuted) }
            }
        }
        .font(.note)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("notice")
        .listRowBackground(Color.brandSurface)
    }
}
