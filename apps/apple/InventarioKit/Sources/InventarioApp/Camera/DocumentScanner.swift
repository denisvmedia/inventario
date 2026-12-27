import InventarioCore
import SwiftUI
import VisionKit

/// The document scanner of the system. It finds the edges of a page and straightens it.
struct DocumentScanner: UIViewControllerRepresentable {
    /// Whether this device has one and the app may use the camera. Without access, the camera of the app says so and
    /// offers the way to Settings.
    static var isUsable: Bool {
        #if DEBUG
        if SampleCamera.wanted != nil { return false }
        #endif
        return VNDocumentCameraViewController.isSupported && DeviceCamera.accessNow != .denied
    }

    /// Gets the pages, or nil when the person has canceled. A failure is one of the camera.
    let done: (Result<[PickedFile], Failure>?) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done) }

    final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        private let done: (Result<[PickedFile], Failure>?) -> Void

        init(_ done: @escaping (Result<[PickedFile], Failure>?) -> Void) { self.done = done }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan
        ) {
            // The scanner gives it away here, and only the actor reads it from now on.
            nonisolated(unsafe) let scan = scan
            let pages = ScannedPages(scan)
            done(.success((0..<scan.pageCount).map { number in .page { try await pages.write(number, to: $0) } }))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done(nil) }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFailWithError error: any Error
        ) {
            done(.failure(.camera))
        }
    }
}

/// The pages of a scan. Each one is a picture in memory only while it is written to its file.
private actor ScannedPages {
    private let scan: VNDocumentCameraScan

    init(_ scan: sending VNDocumentCameraScan) { self.scan = scan }

    func write(_ number: Int, to file: URL) throws {
        try autoreleasepool {
            guard let jpeg = scan.imageOfPage(at: number).jpegData(compressionQuality: 0.85) else {
                throw Failure.storage
            }
            try jpeg.write(to: file)
        }
    }
}
