import CoreTransferable
import InventarioCore
import SwiftUI
import UniformTypeIdentifiers

/// The system copies only the completed file. The temporary directory lives through the export dialog.
private nonisolated final class BackupDownload: Transferable {
    let connection: Connection
    let backup: Backup
    let inventory: Inventory
    let folder = TemporaryFile.picked.url()

    init(connection: Connection, backup: Backup, inventory: Inventory) {
        self.connection = connection
        self.backup = backup
        self.inventory = inventory
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { download in
            let folder = download.folder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(component: download.backup.name)
            try await download.connection.download(download.backup, in: download.inventory, to: file)
            return SentTransferredFile(file)
        }
    }
}

struct BackupDownloadButton: View {
    @Environment(Banners.self) private var banners: Banners?
    @State private var file: BackupDownload?
    @State private var exporting = false
    let workspace: Workspace
    let backup: Backup

    var body: some View {
        Button(.Backups.download, systemImage: "square.and.arrow.down") {
            file = BackupDownload(connection: workspace.connection, backup: backup, inventory: workspace.inventory)
            exporting = true
        }
        .accessibilityIdentifier("download-backup")
        .disabled(file != nil)
        .fileExporter(isPresented: $exporting, item: file, defaultFilename: backup.name) { result in
            file = nil
            switch result {
            case .success: banners?.show(.Backups.fileSaved)
            case .failure(let error): banners?.show((error as? Failure ?? .storage).text)
            }
        } onCancellation: {
            file = nil
        }
    }
}
