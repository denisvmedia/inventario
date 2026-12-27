import SwiftUI

/// Messages about work that has left its screen, such as a saved draft or lost files.
@Observable
final class Banners {
    struct Banner: Identifiable {
        let id = UUID()
        let text: LocalizedStringResource
        var action: Action?
    }

    /// Something that the person can do about it, such as opening what was saved.
    struct Action {
        let title: LocalizedStringResource
        let run: () -> Void
    }

    private(set) var current: Banner?
    /// The height of the tabs below, which a banner must not cover. Nil while no inventory is open. Then the banner is
    /// at the top, because the forms before the sign-in have their button at the bottom.
    var bottom: CGFloat?

    /// Shows one message for some seconds, in the place of the last one.
    func show(_ text: LocalizedStringResource, action: Action? = nil) {
        current = Banner(text: text, action: action)
        text.announce()
    }

    func hide(_ id: UUID) {
        if current?.id == id { current = nil }
    }
}

/// Shows the banner over the whole window.
struct BannerLayer: ViewModifier {
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
    let banners: Banners
    /// The height of what the banner must not cover, where the tabs are out of sight.
    var room: CGFloat?

    func body(content: Content) -> some View {
        let bottom = room ?? banners.bottom
        content
            .overlay(alignment: bottom == nil ? .top : .bottom) {
                if let banner = banners.current {
                    BannerView(banner: banner) { banners.hide(banner.id) }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .padding(.bottom, bottom ?? 0)
                        .ignoresSafeArea(edges: bottom == nil ? [] : .bottom)
                        .transition(.opacity)
                        .task(id: banner.id) {
                            // A button needs more time, and with VoiceOver much more.
                            let time = hasVoiceOver ? 20 : banner.action == nil ? 5 : 8
                            guard (try? await Task.sleep(for: .seconds(time))) != nil else { return }
                            banners.hide(banner.id)
                        }
                }
            }
            .animation(.default, value: banners.current?.id)
    }
}

private struct BannerView: View {
    let banner: Banners.Banner
    let hide: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(banner.text)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("banner")
            if let action = banner.action {
                Button(action.title) {
                    hide()
                    action.run()
                }
                .fontWeight(.semibold)
            }
            Button(action: hide) {
                Image(systemName: "xmark").foregroundStyle(.brandMuted)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(.Common.close))
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .padding(16)
        .frame(maxWidth: 480)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}
