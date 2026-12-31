import InventarioCore
import PhotosUI
import SwiftUI

/// The way to new files that a person has begun. Each page with an `AttachMenu` has one.
@Observable
final class Attaching {
    /// What covers the page while the person takes photos.
    enum Cover: String, Identifiable {
        case photos, documents
        /// The scanner of the system for documents.
        case scanner

        var id: Self { self }
    }

    var cover: Cover?
    var isChoosingPhotos = false
    var isChoosingDocuments = false
    var isChoosingExisting = false
    #if DEBUG
    /// Counts the photos that `SamplePhoto` has stood in for.
    fileprivate(set) var samples = 0
    #endif

    var isActive: Bool { cover != nil || isChoosingPhotos || isChoosingDocuments || isChoosingExisting }

    func choosePhotos() {
        #if DEBUG
        if SamplePhoto.isWanted { return samples += 1 }
        #endif
        isChoosingPhotos = true
    }

    func photographDocument() { cover = DocumentScanner.isUsable ? .scanner : .documents }
}

/// The ways to add files to an item or a place. The page shows what they open with `attaches`.
struct AttachMenu<Title: View>: View {
    let attaching: Attaching
    /// Whether a file that is on the server already makes sense here.
    var offersExisting = true
    @ViewBuilder let title: Title

    var body: some View {
        Menu {
            Section(.Uploads.addPhotosAndDocuments) {
                Button(.Camera.takePhoto, systemImage: "camera") { attaching.cover = .photos }
                Button(action: attaching.photographDocument) {
                    Label(.Camera.photographDocument, systemImage: "document.viewfinder")
                    Text(.Camera.photographDocumentHint)
                }
                Button(.Uploads.pickPhoto, systemImage: "photo.on.rectangle", action: attaching.choosePhotos)
                Button(.Uploads.pickDocument, systemImage: "doc") { attaching.isChoosingDocuments = true }
                if offersExisting {
                    Button(.Uploads.attachExistingFile, systemImage: "paperclip") {
                        attaching.isChoosingExisting = true
                    }
                }
            }
        } label: {
            title
        }
        // The system would turn the order around in a menu that opens upward.
        .menuOrder(.fixed)
    }
}

extension View {
    /// Shows what an `AttachMenu` opens, and sends what the person picks there to `target`. `captures` is for tests.
    func attaches(
        _ attaching: Attaching, to target: UploadTarget, in workspace: Workspace, captures: CaptureStore? = nil
    ) -> some View {
        let captures = captures ?? .ofThisApp(workspace)
        return modifier(
            AttachLayer(
                attaching: attaching, captures: captures.folder(for: target), target: target, workspace: workspace
            )
        )
    }

    /// Shows the camera and the pickers for photos and for documents. `take` gets what the person has added. The
    /// camera keeps its photos in `captures` until then.
    func picksFiles(
        _ attaching: Attaching, captures: CaptureFolder, onFailure: @escaping (Failure) -> Void,
        take: @escaping ([PickedFile]) -> Void
    ) -> some View {
        modifier(FilePickers(attaching: attaching, onFailure: onFailure, take: take))
            .modifier(CameraCover(attaching: attaching, captures: captures, onFailure: onFailure, take: take))
    }
}

private struct AttachLayer: ViewModifier {
    @Environment(Banners.self) private var banners: Banners?
    @Environment(Uploads.self) private var uploads: Uploads?
    @State private var hasLookedForPhotos = false
    @Bindable var attaching: Attaching
    /// Where the camera keeps its photos for the target.
    let captures: CaptureFolder
    let target: UploadTarget
    let workspace: Workspace

    func body(content: Content) -> some View {
        content
            .picksFiles(attaching, captures: captures) {
                tell($0)
            } take: {
                uploads?.take($0, to: target, onFailure: tell)
            }
            .sheet(isPresented: $attaching.isChoosingExisting) {
                ExistingFilePicker(target: target, workspace: workspace)
            }
            .onAppear {
                guard !hasLookedForPhotos, uploads != nil else { return }
                hasLookedForPhotos = true
                // Recover shots from an interrupted launch only. A live camera still owns its photos.
                guard !attaching.isActive else { return }
                uploads?.take(captures.shots().map(PickedFile.shot), to: target, onFailure: tell)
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
