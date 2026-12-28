import InventarioCore
import SwiftUI

struct NoAreas: Error {}

struct LabelsScreen: View {
    private struct Edition: Equatable {
        var sheet: LabelSheet
        var skip = 0
    }

    @Environment(\.open) private var open
    private let start: Edition
    private let workspace: Workspace
    private let target: LabelTarget

    init(_ workspace: Workspace, target: LabelTarget) {
        self.workspace = workspace
        self.target = target
        switch target {
        case .areas(let ids), .items(let ids):
            start = Edition(sheet: ids.count > 1 ? .a4Paper : .single)
        }
    }

    var body: some View {
        let choices = open.state(initial: start)
        let current = choices.value
        PaperScreen(
            title: .Paper.printLabels, name: .Paper.labelsFile, edition: current,
            previewID: "preview-\(current.sheet.rawValue)-\(current.skip)"
        ) {
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(LabelSheet.allCases, id: \.self) { sheet in
                            Button(sheet.title) { choices.value = Edition(sheet: sheet) }
                                .buttonStyle(.bordered)
                                .tint(sheet == current.sheet ? Color.accentColor : Color.secondary)
                                .accessibilityAddTraits(sheet == current.sheet ? .isSelected : [])
                                .accessibilityIdentifier("sheet-\(sheet.rawValue)")
                                .id(sheet)
                        }
                        if current.sheet != .single {
                            Button(.Paper.labelsSkip(current.skip)) {
                                choices.value.skip = (current.skip + 1) % current.sheet.capacity
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("sheet-skip")
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .accessibilityIdentifier("label-sheets")
                // A large text size can leave only the edge of the selected button in sight.
                .onChange(of: current.sheet) { reader.scrollTo(current.sheet, anchor: .center) }
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { _ in
                    reader.scrollTo(current.sheet, anchor: .center)
                }
            }
        } build: { file in
            let labels = try await labels()
            try await LabelPDF.write(labels, sheet: current.sheet, skip: current.skip, to: file)
        }
    }

    private func labels() async throws -> [PrintLabel] {
        let connection = workspace.connection
        let inventory = workspace.inventory
        var result: [PrintLabel] = []
        switch target {
        case .items(let ids):
            for id in ids {
                try Task.checkCancellation()
                let item = try await connection.item(id, in: inventory)
                result.append(try PrintLabel(item: item, inventory: inventory, server: connection.endpoint))
            }
        case .areas(let ids):
            async let areas = connection.areas(of: inventory)
            async let locations = connection.locations(of: inventory)
            let (rooms, places) = try await (areas, locations)
            if rooms.isEmpty { throw NoAreas() }
            let byID = Dictionary(rooms.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let names = Dictionary(places.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            for id in ids.isEmpty ? rooms.map(\.id) : ids {
                guard let area = byID[id] else { throw Failure.missing }
                let location = names[area.location] ?? ""
                result.append(try PrintLabel(
                    area: area, location: location, inventory: inventory, server: connection.endpoint
                ))
            }
        }
        guard !result.isEmpty else { throw Failure.missing }
        return result
    }
}

extension LabelSheet {
    fileprivate var title: LocalizedStringResource {
        switch self {
        case .single: .Paper.labelSingle
        case .a4Paper: .Paper.labelA4
        case .letter: .Paper.labelLetter
        }
    }
}
