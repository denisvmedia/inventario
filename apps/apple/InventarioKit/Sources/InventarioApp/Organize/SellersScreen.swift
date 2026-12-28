import InventarioCore
import SwiftUI

struct SellersScreen: View {
    let workspace: Workspace

    init(_ workspace: Workspace) { self.workspace = workspace }

    var body: some View {
        OrganizeList(
            workspace: workspace, title: .Settings.webSellers, symbol: "storefront",
            empty: .Organize.sellersEmpty, hint: .Organize.sellersEmptyHint, add: .Form.addSeller
        ) { connection, inventory in
            try await connection.sellers(of: inventory)
        } entry: { seller, _ in
            var query = CatalogQuery()
            query.seller = seller.id
            let detail = [itemCount(seller.itemCount), seller.contact].filter { !$0.isBlank }
            return .init(
                name: seller.name, detail: detail.joined(separator: " · "),
                query: seller.itemCount > 0 ? query.text : nil, deletion: seller.deletion
            )
        } editor: { seller, _ in
            SellerEditor(workspace, seller)
        }
    }
}

private extension Seller {
    var deletion: Deletion {
        Deletion(message: .Organize.deleteSellerConfirmation(name, count: itemCount), change: .delete(self))
    }
}

private struct SellerEditor: View {
    let workspace: Workspace
    let seller: Seller?
    @State private var website: String
    @State private var contact: String
    @State private var note: String

    init(_ workspace: Workspace, _ seller: Seller?) {
        self.workspace = workspace
        self.seller = seller
        _website = State(initialValue: seller?.website ?? "")
        _contact = State(initialValue: seller?.contact ?? "")
        _note = State(initialValue: seller?.note ?? "")
    }

    var body: some View {
        let problem = FormLine("website", .url).problem(in: website)
        EntryForm(
            workspace, title: seller == nil ? .Form.addSeller : .Organize.editSeller, label: .Form.sellerName,
            name: seller?.name, limit: 100, deletion: seller?.deletion,
            problem: problem == nil ? nil : .Item.webAddressError
        ) { name in
            .seller(seller, name: name, website: website, contact: contact, note: note)
        } fields: { focus in
            FieldRow(.Form.website, text: $website.limited(to: 2048), prompt: "https://",
                     focus: focus, "website", next: "contact")
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("seller-website")
            FieldRow(.Form.contact, text: $contact.limited(to: 500), focus: focus, "contact", next: "note")
                .accessibilityIdentifier("seller-contact")
            LongFieldRow(.Item.notes, text: $note.limited(to: 2000), lines: 2, focus: focus, "note")
                .accessibilityIdentifier("seller-note")
        }
    }
}
