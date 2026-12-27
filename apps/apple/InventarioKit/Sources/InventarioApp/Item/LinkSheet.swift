import InventarioCore
import SwiftUI

/// Links a document in another system to an item.
struct LinkSheet: View {
    private enum Field {
        case address, title
    }

    private struct Draft: Equatable {
        /// The most code points that the server takes.
        private static let longestAddress = 2048
        private static let longestTitle = 255

        var address = "" {
            didSet { address = address.cut(to: Self.longestAddress) }
        }
        var title = "" {
            didSet { title = title.cut(to: Self.longestTitle) }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var draft = Draft()
    @State private var submission = Submission()
    /// Whether the person has tried to save an address that is none.
    @State private var isAsked = false
    let save: (_ address: String, _ title: String) async throws -> Void

    var body: some View {
        SheetPage(
            title: .Item.linkDocument, isBusy: submission.isBusy, isEdited: draft != Draft(),
            error: error, focus: focus
        ) {
            Section {
                FieldRow(
                    .Item.documentUrl, text: $draft.address, prompt: "https://", focus: $focus, .address, next: .title
                )
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("document-address")
                if let error { ErrorRow(error) }
                FieldRow(.Item.documentTitle, text: $draft.title, focus: $focus, .title)
                    .submitLabel(.done)
                    .onSubmit(submit)
                    .accessibilityIdentifier("document-title")
            }
        } action: {
            MainButton(.Common.save, isBusy: submission.isBusy, action: submit)
        }
        .onAppear { focus = .address }
        .onChange(of: draft) { old, new in
            if old.address != new.address { isAsked = false }
            submission.reset()
        }
    }

    private var error: LocalizedStringResource? {
        submission.failure?.text ?? (isAsked && WebAddress(draft.address) == nil ? .Item.webAddressError : nil)
    }

    private func submit() {
        guard WebAddress(draft.address) != nil else {
            isAsked = true
            focus = .address
            return
        }
        submission.run { [save, draft] in
            try await save(draft.address, draft.title)
        } onSuccess: {
            dismiss()
        }
    }
}
