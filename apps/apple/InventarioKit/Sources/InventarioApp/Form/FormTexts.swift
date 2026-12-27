import InventarioCore
import SwiftUI

extension FormProblem {
    /// What a person reads below the field. `currency` is that of the inventory.
    func text(currency: String) -> LocalizedStringResource {
        switch self {
        case .name: .Form.nameNeeded
        case .type, .value(.choice, _): .Form.choiceError
        case .quantity: .Form.quantityError
        case .valueNeeded: .Form.valueNeeded(currency)
        case .value(.webAddress, _): .Item.webAddressError
        case .value(.email, _): .Common.emailError
        case .value(.amount, _): .Item.amountError
        case .value(.currency, _), .value(.shortCurrency, _): .Form.currencyShort
        case .value(.digits, let limits): .Form.digitsError(limits.first ?? 0, limits.last ?? 0)
        case .value(.length, let limits): .Form.lengthError(limits.first ?? 0)
        }
    }
}

extension FormField {
    private static let names: [FormField: LocalizedStringResource] = [
        .name: .Form.itemName, .type: .Items.filterType, .quantity: .Item.quantityLabel, .area: .Items.area,
        .brand: .Form.brand, .model: .Form.model, .serial: .Item.serialNumber, .notes: .Item.notes,
        .tags: .Items.webTags, .price: .Item.purchasePrice, .currency: .Shell.currency, .value: .Item.currentValue,
        .purchased: .Item.purchaseDate, .seller: .Items.seller, .warranty: .Form.warrantyEnd,
        .warrantyNotes: .Form.warrantyNotes, .shortName: .Form.shortName, .moreSerials: .Form.moreSerials,
        .partNumbers: .Item.partNumbers, .webLinks: .Form.webAddresses
    ]

    /// The name of the field. A custom field has the one that somebody gave it.
    func name(in fields: [CustomField]) -> String {
        if case .custom(let id) = self, let name = fields.first(where: { $0.id == id })?.name, !name.isBlank {
            return name
        }
        return String(localized: Self.names[self] ?? .Form.webCustomFields)
    }

    /// What a test finds the field by.
    var identifier: String {
        switch self {
        case .custom(let id): "field-\(id)"
        case .customCurrency(let id): "currency-\(id)"
        default: "form-\(self)"
        }
    }
}
