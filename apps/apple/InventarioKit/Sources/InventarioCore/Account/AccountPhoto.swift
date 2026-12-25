import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The photo of a person. The server takes a small picture, so a photo from the camera is made smaller first.
enum AccountPhoto {
    /// The longer side of the picture, in pixels.
    static let longestSide = 512
    /// More than the server keeps for a photo.
    static let mostBytes = 8 << 20
    private static let quality = 0.88

    /// Writes `picture` to `file` as a small JPEG. It has nothing of the original but its colors: no place, no time.
    @concurrent
    static func write(_ picture: URL, to file: URL) async throws(Failure) {
        guard let small = PictureFile.decode(picture, longerSide: longestSide), let flat = flattened(small) else {
            throw .photoRefused
        }
        let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        guard let target else { throw .storage }
        CGImageDestinationAddImage(target, flat, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw .storage }
    }

    @concurrent
    static func read(_ file: URL) async throws(Failure) -> CGImage {
        guard let picture = PictureFile.decode(file, longerSide: longestSide) else { throw .unexpected }
        return picture
    }

    /// A JPEG has no transparent parts. They become white, and not black.
    private static func flattened(_ picture: CGImage) -> CGImage? {
        let area = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        let context = CGContext(
            data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
        context?.setFillColor(CGColor(gray: 1, alpha: 1))
        context?.fill(area)
        context?.draw(picture, in: area)
        return context?.makeImage()
    }
}

extension Connection {
    /// The photo of the account. `Failure.missing` means that it has none.
    public func photo() async throws -> CGImage {
        let file = TemporaryFile.photo.url()
        defer { try? FileManager.default.removeItem(at: file) }
        let call = Call(method: .get, url: try endpoint.api(ProfilePhoto.read), patience: .transfer)
        let target = Target(file: file, limit: AccountPhoto.mostBytes)
        _ = try await authorized { try await self.save(call, to: target, as: $0) }
        return try await AccountPhoto.read(file)
    }

    /// Makes a picture the photo of the account, and returns it as the server has it now. `Failure.photoRefused` means
    /// that this device or the server cannot use the picture.
    public func setPhoto(_ picture: URL) async throws -> CGImage {
        let file = TemporaryFile.photo.url()
        defer { try? FileManager.default.removeItem(at: file) }
        try await AccountPhoto.write(picture, to: file)
        let upload = UploadFile(file, name: "avatar.jpg", mimeType: "image/jpeg", field: "avatar")
        do {
            _ = try await self.upload([upload], with: ProfilePhoto.write)
        } catch Failure.invalidFields {
            throw Failure.photoRefused
        }
        return try await AccountPhoto.read(file)
    }

    public func removePhoto() async throws {
        _ = try await api(ProfilePhoto.delete)
    }
}
