import CoreTransferable
import InventarioCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A photo from the library as a file. An image in memory would lose the original format, the place and the date, and
/// it can be too large for that.
private nonisolated struct LibraryPhoto: Transferable {
    let file: URL
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            // The system deletes its file as soon as this returns.
            let copy = TemporaryFile.picked.url()
            try FileManager.default.copyItem(at: received.file, to: copy)
            return LibraryPhoto(file: copy, name: received.file.lastPathComponent)
        }
    }
}

extension PhotosPickerItem {
    /// A copy of the photo in a temporary file, and its name in the library. The library gets it from iCloud first
    /// when it is not on the device.
    nonisolated func copy() async throws -> (file: URL, name: String) {
        guard let photo = try await loadTransferable(type: LibraryPhoto.self) else { throw Failure.storage }
        return (photo.file, photo.name)
    }
}

extension PickedFile {
    nonisolated static func photo(_ item: PhotosPickerItem) -> PickedFile { .photo { try await item.copy() } }
}

#if DEBUG
/// Stands in for the choice of a photo in a test that starts the app with this argument. The picker of the system runs
/// in a process of its own, and what is in the library of a device is not up to the test.
nonisolated enum SamplePhoto {
    static let isWanted = ProcessInfo.processInfo.arguments.contains("-inventario-sample-photo")

    static func fetch() throws -> (file: URL, name: String) {
        let size = CGSize(width: 1200, height: 900)
        let photo = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.8) { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let file = TemporaryFile.picked.url()
        try photo.write(to: file)
        return (file, "Sample photo.jpeg")
    }
}
#endif
