import SwiftUI

/// A page for a person who is not signed in. On a wide screen the form is in the middle, beside the artwork if there is
/// one.
struct StartPage<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var width
    private let hasArtwork: Bool
    private let content: Content

    init(hasArtwork: Bool = false, @ViewBuilder content: () -> Content) {
        self.hasArtwork = hasArtwork
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 0) {
            if hasArtwork && width == .regular {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { Image(.welcome).resizable().scaledToFill() }
                    .clipShape(.rect(cornerRadius: 32))
                    .accessibilityHidden(true)
                    .frame(maxWidth: 480, maxHeight: 480)
                    .padding([.vertical, .leading], 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            content
                .frame(maxWidth: width == .regular ? 520 : .infinity)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: width == .regular ? .center : .top)
        }
        .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
    }
}

/// The title of a page and what it is about, as the first section of its form.
struct PageHeader: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    private let title: LocalizedStringResource
    private let text: LocalizedStringResource?
    private let hasArtwork: Bool

    init(_ title: LocalizedStringResource, text: LocalizedStringResource? = nil, hasArtwork: Bool = false) {
        self.title = title
        self.text = text
        self.hasArtwork = hasArtwork
    }

    var body: some View {
        // A row would cut the text at its round corners, and a header does not.
        Section {} header: {
            VStack(alignment: .leading, spacing: 8) {
                // Beside the form on a wide screen. Large text and a low screen need the room.
                if hasArtwork && width == .compact && height == .regular && !typeSize.isAccessibilitySize {
                    Image(.welcome)
                        .resizable()
                        .scaledToFit()
                        .clipShape(.rect(cornerRadius: 24))
                        .padding(.bottom, 12)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.pageTitle)
                    .foregroundStyle(Color.primary)
                    // It is large at every size, and the field below has to stay in sight.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .accessibilityAddTraits(.isHeader)
                if let text {
                    Text(text).font(.body).foregroundStyle(.brandMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .textCase(nil)
            .padding(.bottom, 8)
            .listRowInsets(EdgeInsets())
        }
    }
}
