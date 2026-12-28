import InventarioCore
import SwiftUI
import UniformTypeIdentifiers

private nonisolated struct CSVFile: Transferable {
    let bytes: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { $0.bytes }
    }
}

struct CSVExport: View {
    @Environment(Banners.self) private var banners: Banners?
    @State private var preparing = false
    @State private var presenting = false
    @State private var file: CSVFile?
    @State private var failure: Failure?
    let workspace: Workspace

    var body: some View {
        VStack(alignment: .leading) {
            PageRow(
                .Reports.exportInsuranceInventory, hint: .Reports.exportCsvHint,
                symbol: "tablecells", hasPage: false
            ) { preparing = true }
            .accessibilityIdentifier("report-csv")
            .disabled(preparing || presenting)
            if preparing { ProgressView() }
            if let failure { FailureRow(failure) { preparing = true } }
        }
        .task(id: preparing) {
            guard preparing else { return }
            failure = nil
            defer { preparing = false }
            do {
                let bytes = try await workspace.connection.insuranceCSV(in: workspace.inventory)
                try Task.checkCancellation()
                file = CSVFile(bytes: bytes)
                presenting = true
            } catch {
                if !Task.isCancelled { failure = error as? Failure ?? .storage }
            }
        }
        .fileExporter(
            isPresented: $presenting, item: file, contentTypes: [.commaSeparatedText],
            defaultFilename: "inventario-insurance-inventory.csv"
        ) { result in
            file = nil
            switch result {
            case .success: banners?.show(.Reports.reportExported)
            case .failure: failure = .storage
            }
        } onCancellation: {
            file = nil
        }
    }
}
