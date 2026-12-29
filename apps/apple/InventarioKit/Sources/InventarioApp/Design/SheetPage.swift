import SwiftUI

/// A form in a sheet. It cannot be lost to a swipe while a request is under way or something is in it.
struct SheetPage<ID: Hashable, Fields: View, Action: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    let title: LocalizedStringResource
    let isBusy: Bool
    let isEdited: Bool
    let error: LocalizedStringResource?
    let focus: ID?
    @ViewBuilder let fields: Fields
    @ViewBuilder let action: Action

    var body: some View {
        NavigationStack {
            ActionForm(error: error, focus: focus) {
                fields
            } action: {
                if !isLow { action }
            }
                .frame(maxHeight: .infinity, alignment: .top)
                .pageBackground()
                .navigationTitle(Text(title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.Common.cancel, role: .cancel) { dismiss() }
                            .disabled(isBusy)
                            .accessibilityIdentifier("cancel")
                    }
                    if isLow {
                        ToolbarItem(placement: .confirmationAction) { action.environment(\.isInBar, true) }
                    }
                }
        }
        .interactiveDismissDisabled(isBusy || isEdited)
    }

    /// Whether the navigation bar, a button below the form and the keyboard would leave no room for a field.
    private var isLow: Bool { height == .compact }
}

/// A sheet with a secret that the server shows only once. Nothing but its button closes it.
struct OncePage<Fields: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: LocalizedStringResource
    let button: LocalizedStringResource
    var onClose: (() -> Void)?
    @ViewBuilder let fields: Fields

    var body: some View {
        NavigationStack {
            ActionForm(error: nil, focus: Int?.none) {
                fields
            } action: {
                MainButton(button, isBusy: false) {
                    if let onClose { onClose() } else { dismiss() }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .pageBackground()
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
    }
}
