import InventarioCore
import SwiftUI

struct InsuranceScreen: View {
    private struct Options: Equatable {
        var location = ""
        var large = false
    }

    @Environment(\.open) private var open
    private let start: Options
    @Environment(\.dynamicTypeSize) private var typeSize
    private let workspace: Workspace
    private let scope: InsuranceScope

    init(_ workspace: Workspace, scope: InsuranceScope) {
        self.workspace = workspace
        self.scope = scope
        var start = Options()
        if case .location(let location) = scope { start.location = location }
        self.start = start
    }

    var body: some View {
        @Bindable var choices = open.state(initial: start)
        let current = choices.value
        PaperScreen(
            title: .Paper.reportFile, name: .Paper.reportFile, edition: current,
            previewID: current.large ? "preview-large" : "preview-report"
        ) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
            layout {
                if case .items = scope {
                    EmptyView()
                } else {
                    Picker(selection: $choices.value.location) {
                        Text(.Paper.wholeInventory).tag("")
                        ForEach(workspace.locations) { location in Text(verbatim: location.name).tag(location.id) }
                    } label: {
                        Text(.Paper.reportScope)
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("report-location")
                }
                Toggle(isOn: $choices.value.large) { Label(.Paper.largePhotos, systemImage: "photo") }
                    .toggleStyle(.button)
                    .accessibilityIdentifier("report-large-photos")
            }
        } build: { file in
            let report = try await report(current)
            try await report.write(to: file)
        }
    }

    private func report(_ options: Options) async throws -> InsurancePDF {
        let inventory = workspace.inventory
        let connection = workspace.connection
        let currency = inventory.currency
        var items: [Item] = []
        switch scope {
        case .items(let ids):
            for id in ids {
                try Task.checkCancellation()
                items.append(try await connection.item(id, in: inventory))
            }
        case .inventory, .location:
            items = try await connection.insuranceItems(in: inventory, location: options.location)
        }
        let places = try await connection.reportPlaces(in: inventory)
        let location = workspace.locations.first { $0.id == options.location }?.name
        let today = Date().formatted(date: .abbreviated, time: .omitted)
        var rows: [InsurancePDF.Row] = []
        let pictures = ReportPictures(files: workspace.files, connection: connection, inventory: inventory)
        for item in items {
            try Task.checkCancellation()
            let photos = try await pictures.load(for: item, count: items.count, large: options.large)
            let fields = fields(of: item, area: places[item.summary.area ?? ""], detailed: items.count == 1)
            rows.append(InsurancePDF.Row(name: item.name, fields: fields, photos: photos))
        }
        func sum(_ prices: [Decimal?]) -> String {
            let sum = ReportSum(prices)
            let amount = sum.amount.price(in: currency)
            guard sum.missing > 0 else { return amount }
            return amount + " (" + String(localized: .Paper.reportLeftOut(sum.missing)) + ")"
        }
        let totals: [InsurancePDF.Field] = items.count == 1 ? [] : [
            .init(.Paper.items, items.count.formatted()),
            .init(.Paper.reportCost, sum(items.map { $0.summary.prices.cost(in: currency) })),
            .init(.Paper.reportWorth, sum(items.map { $0.summary.prices.worth(in: currency) }))
        ]
        return InsurancePDF(
            title: String(localized: .Paper.reportFile),
            subtitle: [inventory.name, location, today].compactMap { $0 }.joined(separator: " · "),
            footer: String(localized: .Paper.reportFooter(inventory.name, today)),
            totals: totals, items: rows, large: options.large
        )
    }

    private func fields(of item: Item, area: String?, detailed: Bool) -> [InsurancePDF.Field] {
        let currency = workspace.inventory.currency
        let prices = item.summary.prices
        let type = workspace.itemTypes.first { $0.slug == item.summary.type }
        let seller = workspace.sellers.first { $0.id == item.seller }
        let purchase = prices.purchase?.price(in: prices.currency.isEmpty ? currency : prices.currency)
        let result: [InsurancePDF.Field] = [
            .init(.Paper.assetId, item.summary.assetID),
            .init(.Paper.filterType, type?.label ?? item.summary.type),
            .init(.Paper.maker, [item.brand, item.model].filter { !$0.isEmpty }.joined(separator: " ")),
            .init(.Paper.serialNumber, item.serials.joined(separator: ", ")),
            .init(.Paper.area, area),
            .init(.Paper.quantityLabel, item.count > 1 ? item.count.formatted() : nil),
            .init(.Paper.purchaseDate, item.purchaseDate?.shown),
            .init(.Paper.purchasePrice, purchase),
            .init(.Paper.seller, seller?.name),
            .init(.Paper.estimatedValue, prices.worth(in: currency)?.price(in: currency)),
            .init(.Paper.warrantyEnd, item.summary.warrantyExpiry?.shown),
            .init(.Paper.notes, detailed ? item.notes : nil)
        ]
        return result.filter { !$0.value.isEmpty }
    }
}

/// Keep at most 20 megapixels for the whole report, including the single-item photo gallery.
nonisolated struct ReportPictures {
    let files: FileCache
    let connection: Connection
    let inventory: Inventory

    static func side(for count: Int) -> Int { Int(sqrt(20_000_000 / Double(max(1, count)))) }

    @concurrent
    func load(for item: Item, count: Int, large: Bool) async throws -> [CGImage] {
        if count == 1 {
            var pictures: [Attachment] = []
            var page = 1
            repeat {
                try Task.checkCancellation()
                let result = try await connection.files(ofItem: item.id, in: inventory, page: page)
                pictures += result.entries.filter(\.isPicture).prefix(12 - pictures.count)
                guard result.hasMore, !result.entries.isEmpty else { break }
                page += 1
            } while pictures.count < 12
            var photos: [CGImage] = []
            let side = min(large ? 1400 : 700, Self.side(for: pictures.count))
            for picture in pictures {
                try Task.checkCancellation()
                let photo = try await files.picture(ofOriginal: picture, longerSide: side)
                photos.append(photo)
            }
            return photos
        }
        guard let cover = item.summary.cover,
              let photo = try await files.picture(of: cover, large ? .detail : .tile) else { return [] }
        let side = Self.side(for: count)
        let longest = max(photo.width, photo.height)
        guard longest > side else { return [photo] }
        let width = max(1, photo.width * side / longest)
        let height = max(1, photo.height * side / longest)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw Failure.storage }
        context.interpolationQuality = .high
        context.draw(photo, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { throw Failure.storage }
        return [image]
    }
}
