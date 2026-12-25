import SwiftUI

/// A form with its main button. The button follows the last field. When the keyboard, large text or a small window
/// leaves less room, the button stays in sight and the fields scroll behind it.
public struct ActionForm<ID: Hashable, Fields: View, Action: View>: View {
    private struct Heights: Equatable {
        let content: CGFloat
        let container: CGFloat
    }

    /// What has to stay in sight, and in how much room.
    private struct Sight: Equatable {
        let focus: ID?
        let error: String?
        let room: CGFloat
    }

    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var fieldsHeight = CGFloat.infinity
    @State private var actionHeight = CGFloat.zero
    @State private var room = CGFloat.zero
    private let error: LocalizedStringResource?
    private let focus: ID?
    private let fields: Fields
    private let action: Action

    /// `error` is the text of the `ErrorRow` among the fields, and `focus` the id of the row that has the keyboard.
    /// Both stay in sight. VoiceOver reads the error when it is new.
    public init(
        error: LocalizedStringResource?, focus: ID?, @ViewBuilder fields: () -> Fields,
        @ViewBuilder action: () -> Action
    ) {
        self.error = error
        self.focus = focus
        self.fields = fields()
        self.action = action()
    }

    public var body: some View {
        ScrollViewReader { scroll in
            Form { fields }
                .formStyle(.grouped)
                .listSectionSpacing(.compact)
                .contentMargins(.top, 8, for: .scrollContent)
                .contentMargins(.horizontal, margin, for: .scrollContent)
                .scrollContentBackground(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .onScrollGeometryChange(for: Heights.self) {
                    Heights(content: $0.contentSize.height, container: $0.containerSize.height)
                } action: { _, new in
                    // A new height of the form brings more rows into it, and the content grows when they are measured.
                    // SwiftUI tells about one change in a frame only, so each step takes a frame of its own.
                    Task { fieldsHeight = new.content }
                }
                // The keyboard comes after the focus.
                .onScrollGeometryChange(for: CGFloat.self) {
                    $0.containerSize.height - $0.contentInsets.top - $0.contentInsets.bottom
                } action: { _, new in
                    room = new
                    show(in: scroll)
                }
                .onChange(of: focus) { withAnimation { show(in: scroll) } }
                .onChange(of: error.map { String(localized: $0) }) {
                    error?.announce()
                    withAnimation { show(in: scroll) }
                }
                // A new row, the keyboard and a turn of the device get their final size only after an animation.
                .task(id: Sight(focus: focus, error: error.map { String(localized: $0) }, room: room)) {
                    guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
                    withAnimation { show(in: scroll) }
                }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            action
                .padding(.horizontal, margin ?? 0)
                .scenePadding(margin == nil ? .horizontal : [])
                .padding(.top, 16)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .background { fadeOut }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { actionHeight = $0 }
        }
        .frame(maxHeight: fieldsHeight + actionHeight)
    }

    /// The space on both sides of the fields and the button. Nil stands for the one of the system. That one differs
    /// between the sides when the form takes only a part of an iPad.
    private var margin: CGFloat? { width == .regular && height == .regular ? 20 : nil }

    /// The page color below the button. The fields fade into it.
    private var fadeOut: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.brandBackground.opacity(0), .brandBackground], startPoint: .top, endPoint: .bottom)
                .frame(height: 16)
            Color.brandBackground
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Large text or an iPhone on its side can make an error higher than the room above the keyboard.
    private var isCramped: Bool { textSize.isAccessibilitySize || height == .compact }

    /// The error is below the field. Without room for both, the field goes to the top and the error follows it.
    private func show(in scroll: ScrollViewProxy) {
        if let focus, error == nil {
            scroll.scrollTo(focus)
        } else if let focus, isCramped {
            scroll.scrollTo(focus, anchor: .top)
        } else if error != nil {
            scroll.scrollTo(ErrorText.rowID)
        }
    }
}

extension EnvironmentValues {
    /// Whether the main button is in a navigation bar, which has little room for it.
    @Entry var isInBar = false
}

/// The one thing that a page is for.
public struct MainButton: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isInBar) private var isInBar
    private let title: LocalizedStringResource
    private let isBusy: Bool
    private let action: () -> Void

    /// The button does nothing while it is busy. It is not disabled then, because it would lose the focus of VoiceOver.
    public init(_ title: LocalizedStringResource, isBusy: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isBusy = isBusy
        self.action = action
    }

    public var body: some View {
        Button {
            if !isBusy { action() }
        } label: {
            Text(title)
                .fontWeight(.semibold)
                .multilineTextAlignment(.center)
                // The button is large, and its text at the largest sizes would hide the fields.
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .opacity(isBusy ? 0 : 1)
                .overlay {
                    if isBusy { ProgressView().tint(.brandOnAccent) }
                }
                .foregroundStyle(isEnabled ? .brandOnAccent : .brandMuted)
        }
        .buttonStyle(.borderedProminent)
        .buttonSizing(isInBar ? .automatic : .flexible)
        .controlSize(isInBar ? .regular : .large)
        .accessibilityLabel(Text(title))
        .accessibilityIdentifier("main-action")
    }
}
