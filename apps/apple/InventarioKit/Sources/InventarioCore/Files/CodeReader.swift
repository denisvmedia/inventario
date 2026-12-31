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
        try await texts(in: file, first: vision)
    }

    /// Core Image reads the same bounded picture when `first` fails or finds nothing. On a simulator Vision fails to
    /// create its barcode detector. Where it cannot load the model of the detector, it finds nothing and reports no
    /// error.
    @concurrent
    static func texts(
        in file: URL, first: @Sendable (CGImage) async throws -> [String]
    ) async throws -> [String] {
        guard let picture = PictureFile.decode(file, longerSide: longerSide) else { return [] }
        var hasLooked = false
        do {
            let texts = try await first(picture)
            guard texts.isEmpty else { return texts }
            hasLooked = true
        } catch is CancellationError {
            throw CancellationError()
        } catch {}
        try Task.checkCancellation()
        guard let detector = CIDetector(
            ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ) else {
            if hasLooked { return [] }
            throw Failure.scanFailed
        }
        return detector.features(in: CIImage(cgImage: picture))
            .compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }

    @Sendable
    private static func vision(_ picture: CGImage) async throws -> [String] {
        var request = DetectBarcodesRequest()
        request.symbologies = [.qr]
        return try await request.perform(on: picture).compactMap(\.payloadString)
    }
}
