import InventarioCore
import PhotosUI
import SwiftUI

/// The way to new files that a person has begun. Each page with an `AttachMenu` has one.
@Observable
final class Attaching {
    var isChoosingPhotos = false
    var isChoosingDocuments = false
    var isChoosingExisting = false
    #if DEBUG
    /// Counts the photos that `SamplePhoto` has stood in for.
    fileprivate(set) var samples = 0
    #endif

    func choosePhotos() {
        #if DEBUG
        if SamplePhoto.isWanted { return samples += 1 }
        #endif
        isChoosingPhotos = true
    }
}

/// The ways to add files to an item or a place. The page shows what they open with `attaches`.
///
/// The camera connects here (#3490): Take a photo and Photograph a document are the first two entries on a device that
/// has a camera.
struct AttachMenu<Title: View>: View {
    let attaching: Attaching
    @ViewBuilder let title: Title

    var body: some View {
        Menu {
            Section(.Uploads.addPhotosAndDocuments) {
                Button(.Uploads.pickPhoto, systemImage: "photo.on.rectangle", action: attaching.choosePhotos)
                Button(.Uploads.pickDocument, systemImage: "doc") { attaching.isChoosingDocuments = true }
                Button(.Uploads.attachExistingFile, systemImage: "paperclip") { attaching.isChoosingExisting = true }
            }
        } label: {
            title
        }
        // The system would turn the order around in a menu that opens upward.
        .menuOrder(.fixed)
    }
}

extension View {
    /// Shows what an `AttachMenu` opens, and sends what the person picks there to `target`.
    func attaches(_ attaching: Attaching, to target: UploadTarget, in workspace: Workspace) -> some View {
        modifier(AttachLayer(attaching: attaching, target: target, workspace: workspace))
    }

    /// Shows the pickers for photos and for documents. `take` gets what the person has picked.
    func picksFiles(
        _ attaching: Attaching, onFailure: @escaping (Failure) -> Void, take: @escaping ([PickedFile]) -> Void
    ) -> some View {
        modifier(FilePickers(attaching: attaching, onFailure: onFailure, take: take))
    }
}

private struct AttachLayer: ViewModifier {
    @Environment(Banners.self) private var banners: Banners?
    @Environment(Uploads.self) private var uploads: Uploads?
    @Bindable var attaching: Attaching
    let target: UploadTarget
    let workspace: Workspace

    func body(content: Content) -> some View {
        content
            .picksFiles(attaching) {
                tell($0)
            } take: {
                uploads?.take($0, to: target, onFailure: tell)
            }
            .sheet(isPresented: $attaching.isChoosingExisting) {
                ExistingFilePicker(target: target, workspace: workspace)
            }
    }

    /// The page can be gone when the last file has been copied.
    private func tell(_ failure: Failure) {
        banners?.show(failure.uploadText)
    }
}

private struct FilePickers: ViewModifier {
    /// The most photos of one choice.
    private static let mostPhotos = 20

    @State private var photos: [PhotosPickerItem] = []
    @Bindable var attaching: Attaching
    let onFailure: (Failure) -> Void
    let take: ([PickedFile]) -> Void

    func body(content: Content) -> some View {
        content
            // `current` leaves a photo as it is in the library. The system would turn it into a JPEG otherwise.
            .photosPicker(
                isPresented: $attaching.isChoosingPhotos, selection: $photos, maxSelectionCount: Self.mostPhotos,
                matching: .images, preferredItemEncoding: .current
            )
            .onChange(of: photos) {
                guard !photos.isEmpty else { return }
                take(photos.map(PickedFile.photo))
                photos = []
            }
            #if DEBUG
            .onChange(of: attaching.samples) { take([.photo(SamplePhoto.fetch)]) }
            #endif
            // The app sends files and no folders. A document that is a folder inside is one, too.
            .fileImporter(
                isPresented: $attaching.isChoosingDocuments, allowedContentTypes: [.data],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let addresses): take(addresses.map(PickedFile.document))
                case .failure: onFailure(.storage)
                }
            }
    }
}
