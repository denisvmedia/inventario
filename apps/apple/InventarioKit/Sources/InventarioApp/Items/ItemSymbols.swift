import InventarioCore
import SwiftUI

extension ItemType {
    /// The system symbol for the icon that somebody chose for the type.
    var symbol: String { Self.symbols[icon] ?? Self.symbol(of: slug) }

    /// The name that a person reads. The types that every inventory begins with can come without one.
    var label: String {
        guard name.isEmpty else { return name }
        return switch slug {
        case "white_goods": String(localized: .Items.typeAppliance)
        case "electronics": String(localized: .Items.typeElectronics)
        case "equipment": String(localized: .Items.typeEquipment)
        case "furniture": String(localized: .Items.typeFurniture)
        case "clothes": String(localized: .Items.typeClothes)
        case "other": String(localized: .Items.typeOther)
        default: slug
        }
    }

    /// The symbol of a type that has no icon, or that the app does not know yet.
    static func symbol(of slug: String) -> String {
        switch slug {
        case "white_goods": "refrigerator"
        case "electronics": "laptopcomputer"
        case "equipment": "wrench.adjustable"
        case "furniture": "chair.lounge"
        case "clothes": "tshirt"
        default: "shippingbox"
        }
    }

    /// The icons that the server keeps for item types, in the order in which a person chooses from them.
    static let symbols: KeyValuePairs<String, String> = [
        "package": "shippingbox", "laptop": "laptopcomputer", "smartphone": "smartphone", "tv": "tv",
        "camera": "camera", "headphones": "headphones", "gamepad-2": "gamecontroller", "watch": "applewatch",
        "refrigerator": "refrigerator", "washing-machine": "washer", "cooking-pot": "frying.pan", "wine": "wineglass",
        "armchair": "chair.lounge", "sofa": "sofa", "bed": "bed.double", "lamp": "lamp.table", "sprout": "leaf",
        "wrench": "wrench.adjustable", "hammer": "hammer", "drill": "screwdriver", "car": "car", "bike": "bicycle",
        "sailboat": "sailboat", "plane": "airplane", "tent": "tent", "dumbbell": "dumbbell", "shirt": "tshirt",
        "gem": "diamond", "glasses": "eyeglasses", "book-open": "book", "music": "music.note", "disc-3": "opticaldisc",
        "guitar": "guitars", "palette": "paintpalette", "coins": "dollarsign.circle", "stamp": "seal",
        "layers": "square.stack.3d.up", "toy-brick": "teddybear", "baby": "stroller", "paw-print": "pawprint",
        "briefcase": "briefcase", "gift": "gift"
    ]
}

extension KeyValuePairs where Key == String {
    fileprivate subscript(key: String) -> Value? { first { $0.key == key }?.value }
}
