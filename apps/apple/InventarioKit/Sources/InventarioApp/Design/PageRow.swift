import SwiftUI

/// A row that leads to a page or begins something: a symbol, a title, and what is good to know before.
struct PageRow: View {
    private let title: LocalizedStringResource
    private let detail: Text?
    private let symbol: String
    private let hasPage: Bool
    private let action: () -> Void

    /// `symbol` is the name of a system symbol. Without `hasPage`, nothing says that another page comes.
    init(
        _ title: LocalizedStringResource, detail: Text? = nil, symbol: String, hasPage: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.hasPage = hasPage
        self.action = action
    }

    init(
        _ title: LocalizedStringResource, hint: LocalizedStringResource, symbol: String, hasPage: Bool = true,
        action: @escaping () -> Void
    ) {
        self.init(title, detail: Text(hint), symbol: symbol, hasPage: hasPage, action: action)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).foregroundStyle(Color.primary)
                        detail.font(.note).foregroundStyle(.brandMuted)
                    }
                } icon: {
                    Image(systemName: symbol).foregroundStyle(.tint)
                }
                .labelStyle(.row)
                .frame(maxWidth: .infinity, alignment: .leading)
                if hasPage { PageArrow() }
            }
            .multilineTextAlignment(.leading)
            .contentShape(.rect)
        }
    }
}

/// The symbol and the texts of a row. With the largest text, the system would let every text flow around the symbol, so
/// the symbol is above them there.
struct RowLabelStyle: LabelStyle {
    @Environment(\.dynamicTypeSize) private var typeSize

    func makeBody(configuration: Configuration) -> some View {
        // Keep the title and its VoiceOver identity when the icon moves above it.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            configuration.icon.frame(minWidth: typeSize.isAccessibilitySize ? nil : 26)
            configuration.title
        }
    }
}

extension LabelStyle where Self == RowLabelStyle {
    static var row: Self { Self() }
}

/// Says that a row opens a page.
struct PageArrow: View {
    var body: some View {
        Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.brandMuted)
            .accessibilityHidden(true)
    }
}

/// The name of a section. The system would take a gray that is hard to read on the page.
struct SectionName: View {
    private let name: LocalizedStringResource

    init(_ name: LocalizedStringResource) {
        self.name = name
    }

    var body: some View {
        Text(name).foregroundStyle(.brandMuted).textCase(nil)
    }
}

extension View {
    /// The look of a list that is a page of its own: the colors of the brand and a small title.
    func pageList(_ title: LocalizedStringResource) -> some View {
        contentMargins(.top, 8, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .readableRows()
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
    }
}

extension View {
    /// Puts the page color behind everything, also behind the keyboard. After a sheet with a keyboard, the system can
    /// leave the room of that keyboard out of the pages below it, and they would be black or white there.
    public func pageBackground() -> some View {
        background { Color.brandBackground.ignoresSafeArea() }
    }
}
