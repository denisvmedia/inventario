import InventarioCore
import SwiftUI

/// The camera or the document scanner over a page that wants more files. The page keeps its state below it.
struct CameraCover: ViewModifier {
    /// The most photos of one use.
    private static let mostPhotos = 10

    @Bindable var attaching: Attaching
    let captures: CaptureFolder
    let onFailure: (Failure) -> Void
    let take: ([PickedFile]) -> Void

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $attaching.cover) { cover in
            switch cover {
            case .photos, .documents:
                AttachCamera(isDocument: cover == .documents, limit: Self.mostPhotos, captures: captures, done: finish)
            case .scanner:
                DocumentScanner(done: finish).ignoresSafeArea()
            }
        }
    }

    private func finish(_ end: CameraEnd) {
        attaching.cover = nil
        if case .files(let shots, let picked) = end { take(shots.map(PickedFile.shot) + picked) }
    }

    private func finish(_ scan: Result<[PickedFile], Failure>?) {
        attaching.cover = nil
        switch scan {
        case .success(let pages): take(pages)
        case .failure(let failure): onFailure(failure)
        case nil: break
        }
    }
}

private struct AttachCamera: View {
    @State private var model = Once<CameraModel>()
    let isDocument: Bool
    let limit: Int
    let captures: CaptureFolder
    let done: (CameraEnd) -> Void

    var body: some View {
        CameraScreen(
            model: model.value {
                CameraModel(
                    .attach(isDocument: isDocument), limit: limit, device: DeviceCamera.make(), folder: captures
                )
            }, done: done
        )
    }
}
