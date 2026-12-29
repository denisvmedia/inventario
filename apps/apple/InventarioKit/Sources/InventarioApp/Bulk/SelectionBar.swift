import SwiftUI

/// Something that can be done with all selected rows.
struct SelectionAction: Identifiable {
    let id: String
    let title: LocalizedStringResource
    let symbol: String
    var role: ButtonRole?
    let run: () -> Void
}

extension View {
    /// Shows a bar with `actions` at the lower edge while somebody selects rows. In a narrow window it takes the place
    /// of the tabs. `isBusy` is for a change that is under way.
    func selectionBar(
        _ selection: Selection, isBusy: Bool, selectAll: @escaping () -> Void, actions: [SelectionAction],
        more: [SelectionAction] = []
    ) -> some View {
        modifier(SelectionBar(selection: selection, isBusy: isBusy, selectAll: selectAll, actions: actions, more: more))
    }
}

private struct SelectionBar: ViewModifier {
    @Environment(\.frameLayout) private var layout
    @State private var showsMore = false
    let selection: Selection
    let isBusy: Bool
    let selectAll: () -> Void
    let actions: [SelectionAction]
    let more: [SelectionAction]

    func body(content: Content) -> some View {
        content
            .toolbarVisibility(selection.isActive && !layout.isWide ? .hidden : .automatic, for: .tabBar)
            .toolbar {
                if selection.isActive {
                    ToolbarItemGroup(placement: .bottomBar) { ForEach(actions.dropLast(), content: button) }
                    ToolbarSpacer(.flexible, placement: .bottomBar)
                    ToolbarItem(placement: .bottomBar) { middle }
                    ToolbarSpacer(.flexible, placement: .bottomBar)
                    ToolbarItemGroup(placement: .bottomBar) {
                        ForEach(actions.suffix(1), content: button)
                        if !more.isEmpty {
                            Button(.Places.moreActions, systemImage: "ellipsis") { showsMore = true }
                                .disabled(selection.ids.isEmpty || isBusy)
                                .accessibilityIdentifier("bulk-more")
                                // A bottom-bar menu can open behind the software keyboard on iOS 27.
                                .confirmationDialog(Text(.Places.moreActions), isPresented: $showsMore) {
                                    ForEach(more) { action in
                                        Button(action.title, systemImage: action.symbol, action: action.run)
                                            .accessibilityIdentifier(action.id)
                                    }
                                }
                        }
                    }
                }
            }
    }

    @ViewBuilder private var middle: some View {
        if isBusy {
            ProgressView()
        } else {
            Button(action: selectAll) {
                AtMost(width: textWidth) { Text(.Bulk.selectAll).lineLimit(1).minimumScaleFactor(0.5) }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityShowsLargeContentViewer()
            .accessibilityIdentifier("select-all")
        }
    }

    /// The room between the buttons with a symbol. When a text needs more, the system moves it and Trash into a menu.
    private var textWidth: CGFloat {
        let width = layout.isNarrowed ? layout.listWidth : layout.size.width
        return max(width - 120 - 48 * CGFloat(actions.count + (more.isEmpty ? 0 : 1)), 60)
    }

    private func button(_ action: SelectionAction) -> some View {
        Button(action.title, systemImage: action.symbol, role: action.role, action: action.run)
            .labelStyle(.iconOnly)
            .disabled(selection.ids.isEmpty || isBusy)
            .accessibilityShowsLargeContentViewer()
            .accessibilityIdentifier(action.id)
    }
}

/// Gives a view the size that it wants, but no more than `width`. A bar of the system asks for nothing else than that
/// size, and a frame with a maximum does not change it.
private struct AtMost: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width <= width ? ideal : CGSize(width: width, height: ideal.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        for view in subviews { view.place(at: center, anchor: .center, proposal: ProposedViewSize(bounds.size)) }
    }
}

/// The top row of a list while somebody selects rows: how many there are, and the way out.
struct SelectionHead: View {
    let selection: Selection

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: BarSize.spacing) {
                SelectionCount(selection: selection)
                Spacer(minLength: 0)
                EndSelectionButton(selection: selection)
            }
            .padding(.horizontal, BarSize.margin)
            .frame(height: BarSize.row, alignment: .top)
        }
    }
}

struct SelectionCount: View {
    let selection: Selection

    var body: some View {
        Text(.Bulk.selectedCount(selection.ids.count))
            .font(.headline)
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(.default, value: selection.ids.count)
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.horizontal, 18)
            .frame(height: BarSize.button)
            .glassEffect(.regular, in: .capsule)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("selected-count")
    }
}

struct EndSelectionButton: View {
    let selection: Selection

    var body: some View {
        Button(action: selection.end) {
            Label { Text(.Common.close) } icon: { Image(systemName: "xmark") }
                .labelStyle(.iconOnly)
                .barSymbol()
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier("end-selection")
    }
}
