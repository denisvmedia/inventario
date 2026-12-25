import InventarioCore
import SwiftUI

/// Links a document in another system to an item.
struct LinkSheet: View {
    private enum Field {
        case address, title
    }

    /// The most code points that the server takes.
    private static let longestAddress = 2048
    private static let longestTitle = 255

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var address = ""
    @State private var title = ""
    @State private var submission = Submission()
    /// Whether the person has tried to save an address that is none.
    @State private var isAsked = false
    let save: (_ address: String, _ title: String) async throws -> Void

    var body: some View {
        SheetPage(
            title: .Item.linkDocument, isBusy: submission.isBusy, isEdited: !address.isEmpty || !title.isEmpty,
            error: error, focus: focus
        ) {
            Section {
                FieldRow(
                    .Item.documentUrl, text: $address, prompt: "https://", focus: $focus, .address, next: .title
                )
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("document-address")
                if let error { ErrorRow(error) }
                FieldRow(.Item.documentTitle, text: $title, focus: $focus, .title)
                    .submitLabel(.done)
                    .onSubmit(submit)
                    .accessibilityIdentifier("document-title")
            }
        } action: {
            MainButton(.Common.save, isBusy: submission.isBusy, action: submit)
        }
        .onAppear { focus = .address }
        .onChange(of: address) { _, new in
            address = new.cut(to: Self.longestAddress)
            isAsked = false
            submission.reset()
        }
        .onChange(of: title) { _, new in
            title = new.cut(to: Self.longestTitle)
            submission.reset()
        }
    }

    private var error: LocalizedStringResource? {
        submission.failure?.text ?? (isAsked && WebAddress(address) == nil ? .Item.webAddressError : nil)
    }

    private func submit() {
        guard WebAddress(address) != nil else {
            isAsked = true
            focus = .address
            return
        }
        submission.run { [save, address, title] in
            try await save(address, title)
        } onSuccess: {
            dismiss()
        }
    }
}
