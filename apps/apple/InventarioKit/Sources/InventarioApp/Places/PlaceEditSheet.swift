import InventarioCore
import SwiftUI

/// The form for a location or an area.
private struct PlaceEditSheet: View {
    private enum Field {
        case name, description, address
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var editor: PlaceEditor
    private let onDeleted: () -> Void

    init(_ edit: PlaceEdit, in workspace: Workspace, onDeleted: @escaping () -> Void) {
        _editor = State(initialValue: PlaceEditor(edit, in: workspace))
        self.onDeleted = onDeleted
    }

    var body: some View {
        SheetPage(
            title: title, isBusy: editor.submission.isBusy, isEdited: editor.isEdited,
            error: editor.submission.failure?.text, focus: focus
        ) {
            Section {
                fields
                if let failure = editor.submission.failure { ErrorRow(failure.text) }
            }
            .disabled(editor.submission.isBusy)
            Section(.Shell.icon) { IconGrid(icons: editor.icons, icon: $editor.icon) }
                .listRowBackground(Color.brandSurface)
                .disabled(editor.submission.isBusy)
            if editor.id != nil { Section { deletion }.listRowBackground(Color.brandSurface) }
        } action: {
            MainButton(.Common.save, isBusy: editor.submission.isBusy) { editor.save(onEnd: end) }
                .disabled(!editor.isComplete && !editor.submission.isBusy)
        }
        // Somebody who opens a place to look at it needs no keyboard.
        .onAppear { if editor.id == nil { focus = .name } }
        .onChange(of: editor.location, editor.submission.reset)
        .onChange(of: editor.area, editor.submission.reset)
    }

    private var title: LocalizedStringResource {
        switch (editor.kind, editor.id) {
        case (.area, nil): .Places.addArea
        case (.area, _): .Places.editArea
        case (.location, nil): .Places.addLocation
        case (.location, _): .Places.editLocation
        }
    }

    @ViewBuilder private var fields: some View {
        FieldRow(
            editor.kind == .area ? .Places.areaName : .Places.locationName, text: $editor.name, focus: $focus, .name,
            next: editor.kind == .area ? nil : .description
        )
        .textInputAutocapitalization(.sentences)
        .accessibilityIdentifier("place-name")
        if editor.kind == .location {
            FieldRow(
                .Shell.description, text: $editor.location.description, focus: $focus, .description, next: .address
            )
            .textInputAutocapitalization(.sentences)
            .accessibilityIdentifier("place-description")
            LongFieldRow(.Places.locationAddress, text: $editor.location.address, focus: $focus, .address)
                .accessibilityIdentifier("place-address")
        } else if editor.hasLocations {
            Picker(.Places.parentLocation, selection: $editor.area.location) {
                if editor.area.location.isEmpty { Text(.Places.choose).tag("") }
                ForEach(editor.locations) { location in
                    Text(verbatim: [location.icon, location.name].filter { !$0.isBlank }.joined(separator: " "))
                        .tag(location.id)
                }
            }
            .listRowBackground(Color.brandSurface)
            .accessibilityIdentifier("place-location")
        }
    }

    private var deletion: some View {
        Button(.Places.deletePlace, role: .destructive) { editor.asksToDelete = true }
            .foregroundStyle(.brandDanger)
            .frame(maxWidth: .infinity)
            .disabled(editor.submission.isBusy)
            .accessibilityIdentifier("delete-place")
            // An alert, as for the other deletions in the app. A confirmation dialog would show no way back.
            .alert(Text(.Places.deletePlace), isPresented: $editor.asksToDelete) {
                Button(.Common.delete, role: .destructive) { editor.delete(onEnd: end) }
                    .accessibilityIdentifier("confirm-delete-place")
                Button(.Common.cancel, role: .cancel) {}
            } message: {
                Text(
                    editor.kind == .area
                        ? .Places.removeAreaConfirmation(editor.oldName)
                        : .Places.removeLocationConfirmation(editor.oldName)
                )
            }
    }

    private func end(_ end: PlaceEditor.End) {
        dismiss()
        if end == .deleted { onDeleted() }
    }
}

/// Shows the form for `edited`.
struct PlaceEditLayer: ViewModifier {
    @Binding var edited: PlaceEdit?
    let workspace: Workspace
    /// Leaves the page of a place that is gone.
    var onDeleted: () -> Void = {}

    func body(content: Content) -> some View {
        content.sheet(item: $edited) { PlaceEditSheet($0, in: workspace, onDeleted: onDeleted) }
    }
}
