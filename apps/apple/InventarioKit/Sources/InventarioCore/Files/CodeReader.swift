import CoreGraphics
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
        return try await request.perform(on: picture).compactMap(\.payloadString)
    }
}
