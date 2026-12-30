import SwiftUI

/// A form with its main button. The button follows the last field. When the keyboard, large text or a small window
/// leaves less room, the button stays in sight and the fields scroll behind it.
public struct ActionForm<ID: Hashable, Fields: View, Action: View>: View {
    private struct Heights: Equatable {
        let content: CGFloat
        let container: CGFloat
    }

    private enum Target { case error, focus }

    /// What has to stay in sight, and in how much room. The height of all rows changes when one comes or goes, and that
    /// moves the ones below it.
    private struct Sight: Equatable {
        let focus: ID?
        let error: String?
        let isErrorCovered: Bool
        let room: CGFloat
        let height: CGFloat
    }

    private var sight: Sight {
        Sight(focus: focus, error: errorText, isErrorCovered: isErrorCovered, room: room, height: fieldsHeight)
    }

    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @State private var fieldsHeight = CGFloat.infinity
    @State private var actionHeight = CGFloat.zero
    @State private var room = CGFloat.zero
    @State private var place = ErrorPlace()
    /// The row to keep in sight, which is the newer one. Nil after the person has moved the form.
    @State private var target: Target? = .error
    /// Whether nothing has changed for a moment.
    @State private var isAtRest = true
    private let error: LocalizedStringResource?
    private let focus: ID?
    private let fields: Fields
    private let action: Action

    /// `error` is the text of an `ErrorRow` among the fields, and `focus` the id of the row that has the keyboard.
    /// The one that is newer stays in sight. VoiceOver reads the error when it is new.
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
            Form { fields.environment(\.errorPlace, place) }
                .background { WindowFinder(place: place) }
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
                    target = target ?? .focus
                    Task { show(in: scroll) }
                }
                .onChange(of: focus) {
                    // A focus that moves together with a new error belongs to it: it goes to the field that is wrong.
                    if isAtRest { target = .focus }
                    Task { show(in: scroll, .default) }
                }
                .onChange(of: errorText, initial: true) { place.text = errorText }
                .onChange(of: errorText) {
                    target = .error
                    isAtRest = false
                    error?.announce()
                    Task { show(in: scroll, .default) }
                }
                // The person says what is in sight, until something else changes.
                .onScrollPhaseChange { _, phase in if phase == .interacting { target = nil } }
                // A new row, the keyboard and a turn of the device get their final size only after an animation. With
                // the keyboard, the system also moves the list to the text field, and the error behind the button.
                .task(id: sight) { await settle(in: scroll) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            action
                .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY }, action: {
                    place.buttonTop = $0
                })
                .padding(.horizontal, margin ?? 0)
                .scenePadding(margin == nil ? .horizontal : [])
                .padding(.top, ErrorPlace.fadeHeight)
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
                .frame(height: ErrorPlace.fadeHeight)
            Color.brandBackground
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var errorText: String? { error.map { String(localized: $0) } }

    private var isErrorCovered: Bool { target == .error && error != nil && place.isCovered }

    /// Shows the row again after each animation. The list ignores a request that comes while the system moves it, so
    /// there are some more for an error that is still covered.
    private func settle(in scroll: ScrollViewProxy) async {
        for _ in 0..<5 {
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            isAtRest = true
            show(in: scroll, .default)
            if !isErrorCovered { return }
        }
    }

    /// The list of iOS 26 ends the app when it has to scroll to a row that it does not have yet, or no longer has. The
    /// rows and the scroll both wait for the next frame, and something can change until then. So the window first gets
    /// the rows of this moment, and then carries out the scroll. It cannot do that during a change of the form, so
    /// that calls this in a task.
    private func show(in scroll: ScrollViewProxy, _ animation: Animation? = nil) {
        guard let window = place.window else { return }
        window.layoutIfNeeded()
        withAnimation(animation) { move(scroll) }
        window.layoutIfNeeded()
    }

    /// `place` knows the error of this moment. A task that has waited can still have an old one.
    private func move(_ scroll: ScrollViewProxy) {
        if let errorText = place.text, target == .error {
            // Without an anchor, the list does not move for a row that is in sight only in part. An error in large text
            // can be higher than the room, and then its first line matters.
            let isTooHigh = place.height > room
            scroll.scrollTo(ErrorRow.id(errorText), anchor: isErrorCovered ? (isTooHigh ? .top : .bottom) : nil)
        } else if let focus, target != nil {
            scroll.scrollTo(focus)
        }
    }
}

/// Where the error and button are in the window. The form only needs to
/// update as the error enters or leaves the fade above the button.
@Observable
final class ErrorPlace {
    static let fadeHeight: CGFloat = 16
    private(set) var isCovered = false
    var height: CGFloat { frame?.height ?? 0 }
    /// The error to look at, and the places of all errors by their texts.
    @ObservationIgnored var text: String? { didSet { compare() } }
    @ObservationIgnored var frames: [String: CGRect] = [:] { didSet { compare() } }
    @ObservationIgnored fileprivate weak var finder: UIView?
    @ObservationIgnored var buttonTop = CGFloat.infinity { didSet { compare() } }

    var window: UIWindow? { finder?.window }

    private var frame: CGRect? { text.flatMap { frames[$0] } }

    private func compare() {
        // The measured frame excludes the list row's bottom inset. Keeping the
        // text clear of the fade also leaves room for the rest of the row.
        let isCovered = frame.map { $0.maxY > buttonTop - Self.fadeHeight } ?? false
        if isCovered != self.isCovered { self.isCovered = isCovered }
    }
}

/// An empty view behind the form, which knows its window.
private struct WindowFinder: UIViewRepresentable {
    let place: ErrorPlace

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { place.finder = view }
}

extension EnvironmentValues {
    /// Where an `ErrorRow` puts its place in the window.
    @Entry var errorPlace: ErrorPlace?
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
        .onChange(of: isBusy) {
            if isBusy, title.key == LocalizedStringResource.Common.save.key {
                LocalizedStringResource.Common.saving.announce()
            }
        }
    }
}
