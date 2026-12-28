import Foundation

/// A QR code carries the web address that Endpoint.label reads, including the server's prefix.
public struct PrintLabel: Sendable {
    public let lines: [String]
    public let address: URL

    public init(item: Item, inventory: Inventory, server: Endpoint) throws {
        lines = [item.summary.assetID, item.name, item.serials.first ?? ""]
        address = try server.site(["g", inventory.slug, "commodities", item.id])
    }

    public init(area: Area, location: String, inventory: Inventory, server: Endpoint) throws {
        lines = [area.name, location, inventory.name]
        address = try server.site(["g", inventory.slug, "areas", area.id])
    }
}

/// Actual sheet dimensions in printer's points. The skip applies to the first sheet only.
extension LabelSheet {
    private static let pointsPerMM = 72.0 / 25.4

    public var capacity: Int { columns * rows }

    public var page: CGSize {
        switch self {
        case .single: CGSize(width: 63.5 * Self.pointsPerMM, height: 38.1 * Self.pointsPerMM)
        case .a4Paper: CGSize(width: 210 * Self.pointsPerMM, height: 297 * Self.pointsPerMM)
        case .letter: CGSize(width: 612, height: 792)
        }
    }

    public func position(_ index: Int, skipping: Int) -> (page: Int, frame: CGRect) {
        let slot = index + skipping % capacity
        let column = CGFloat(slot % columns)
        let row = CGFloat((slot % capacity) / columns)
        let frame: CGRect
        switch self {
        case .single:
            frame = CGRect(origin: .zero, size: page)
        case .a4Paper:
            frame = CGRect(
                x: (7.21 + column * 66.04) * Self.pointsPerMM, y: (15.15 + row * 38.1) * Self.pointsPerMM,
                width: 63.5 * Self.pointsPerMM, height: 38.1 * Self.pointsPerMM
            )
        case .letter:
            frame = CGRect(x: 13.5 + column * 198, y: 36 + row * 72, width: 189, height: 72)
        }
        return (slot / capacity, frame)
    }
}
