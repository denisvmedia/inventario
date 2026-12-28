import Foundation
import InventarioCore

extension TokenForm {
    init(_ needs: TokenNeeds, delivery: Inventory?) {
        self.init(needs)
        if let delivery {
            name = "Paperless-ngx, \(delivery.name)".cut(to: NewAccessToken.longestName)
            scope = .intake
            inventory = delivery.id
        }
    }
}

/// The setup instructions travel to another computer. Only the creation sheet ever sees the actual token.
struct Paperless {
    static let guide = URL(
        string: "https://denisvmedia.github.io/inventario/edge/"
            + "documents-from-other-systems/#choose-when-and-where-to-send"
    )

    struct Field: Identifiable {
        let id: String
        let value: String
    }

    static let fields = [
        Field(id: "title", value: "{{doc_title}}"),
        Field(id: "document_id", value: "{{doc_id}}"),
        Field(id: "source_system", value: "paperless-ngx"),
        Field(id: "source_name", value: "Paperless-ngx"),
        Field(id: "source_url", value: "{{doc_url}}"),
        Field(id: "seller", value: "{{correspondent}}"),
        Field(id: "purchase_date", value: "{{created}}"),
        custom("asset_id", "Inventario asset ID"),
        custom("amount", "Price"),
        custom("warranty_expires_at", "Warranty until"),
        Field(
            id: "document_type",
            value: #"{% if document_type == "Invoice" %}invoice{% elif document_type == "Warranty" %}warranty"#
                + #"{% elif document_type == "Manual" %}manual{% endif %}"#
        ),
        custom("serial_number", "Serial number"),
        custom("notes", "Inventario notes")
    ]

    private static func custom(_ id: String, _ name: String) -> Field {
        Field(id: id, value: #"{{ custom_fields | get_cf_value("\#(name)", "") }}"#)
    }

    let address: String

    init(_ endpoint: Endpoint, inventory: Inventory) {
        address = "\(endpoint.address)/g/\(inventory.slug)/intake"
    }

    var instructions: String {
        (["URL: \(address)", "Authorization: Bearer <token>"] + Self.fields.map { "\($0.id): \($0.value)" })
            .joined(separator: "\n")
    }
}
