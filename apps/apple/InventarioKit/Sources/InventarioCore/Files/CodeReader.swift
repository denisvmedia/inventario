import CoreGraphics
import CoreImage
import Foundation
import Vision

/// Finds QR codes on a picture that a person has chosen.
public enum CodeReader {
    /// A code that is small on a large photo still has enough pixels.
    private static let longerSide = 3000

    /// The texts of all codes on a picture.
    @concurrent
    public static func texts(in file: URL) async throws -> [String] {
        guard let picture = PictureFile.decode(file, longerSide: longerSide) else { return [] }
        var request = DetectBarcodesRequest()
        request.symbologies = [.qr]
        do {
            return try await request.perform(on: picture).compactMap(\.payloadString)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Vision can fail to create its barcode detector, including on the iOS simulator.
            // Reuse the same bounded picture. A successful Vision scan with no codes is final.
            try Task.checkCancellation()
            guard let detector = CIDetector(
                ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
            ) else { throw Failure.scanFailed }
            return detector.features(in: CIImage(cgImage: picture))
                .compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        }
    }
}
