import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import InventarioCore

/// The server takes four formats of pictures.
@Suite(.timeLimit(.minutes(5)))
struct UploadPictureTests {
    /// 48 x 32 pixels, turned by 90 degrees, from 2026-05-01.
    private static let heic = """
        AAAAJGZ0eXBoZWljAAAAAG1pZjFNaVBybWlhZk1pSEJoZWljAAACCG1ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAHBpY3QAAAAAAAAA
        AAAAAAAAAAAAJGRpbmYAAAAcZHJlZgAAAAAAAAABAAAADHVybCAAAAABAAAADnBpdG0AAAAAAAEAAABhaWluZgAAAAAAAwAAABVp
        bmZlAgAAAAABAABodmMxAAAAABVpbmZlAgAAAQACAABFeGlmAAAAAClpbmZlAgAAAQADAABtaW1lAGFwcGxpY2F0aW9uL3JkZit4
        bWwAAAAAKGlyZWYAAAAAAAAADmNkc2MAAgABAAEAAAAOY2RzYwADAAEAAQAAAOZpcHJwAAAAxWlwY28AAAATY29scm5jbHgAAgAC
        AAaAAAAADGNsbGkAywBAAAAAFGlzcGUAAAAAAAAAMAAAACAAAAAJaXJvdAMAAAAQcGl4aQAAAAADCAgIAAAAcWh2Y0MBA3AAAACw
        AAAAAAAe8AD8/fj4AAALA6AAAQAXQAEMAf//A3AAAAMAsAAAAwAAAwAecCShAAEAI0IBAQNwAAADALAAAAMAAAMAHqAUIEHBzCOI
        e5FlU3AgIGAIogABAAlEAcBiiyERTZAAAAAZaXBtYQAAAAAAAAABAAEGgQIDBYaEAAAAOmlsb2MAAAAARAAAAwABAAAAAQAAA/sA
        AAA/AAIAAAABAAACPAAAAFYAAwAAAAEAAAKSAAABaQAAAAFtZGF0AAAAAAAAAg4AAAAGRXhpZgAATU0AKgAAAAgAAgESAAMAAAAB
        AAYAAIdpAAQAAAABAAAAJgAAAAAAAZADAAIAAAAUAAAAOAAAAAAyMDI2OjA1OjAxIDEwOjIwOjMwADx4OnhtcG1ldGEgeG1sbnM6
        eD0iYWRvYmU6bnM6bWV0YS8iIHg6eG1wdGs9IlhNUCBDb3JlIDYuMC4wIj4KICAgPHJkZjpSREYgeG1sbnM6cmRmPSJodHRwOi8v
        d3d3LnczLm9yZy8xOTk5LzAyLzIyLXJkZi1zeW50YXgtbnMjIj4KICAgICAgPHJkZjpEZXNjcmlwdGlvbiByZGY6YWJvdXQ9IiIK
        ICAgICAgICAgICAgeG1sbnM6cGhvdG9zaG9wPSJodHRwOi8vbnMuYWRvYmUuY29tL3Bob3Rvc2hvcC8xLjAvIj4KICAgICAgICAg
        PHBob3Rvc2hvcDpEYXRlQ3JlYXRlZD4yMDI2LTA1LTAxVDEwOjIwOjMwPC9waG90b3Nob3A6RGF0ZUNyZWF0ZWQ+CiAgICAgIDwv
        cmRmOkRlc2NyaXB0aW9uPgogICA8L3JkZjpSREY+CjwveDp4bXBtZXRhPgoAAAA7KAGvo0v3yr/oO/QulWH+gn95nREHrYS2hedI
        d4hvsrwltwrfmVwSbjShQK2MLm3+TMQaS+zI6pk+YT8=
        """

    private let names = FileName.Defaults(photo: "Photo", document: "Document")

    /// The file as it waits for its upload, and what is in it.
    private func staged(
        _ name: String, _ content: Data, isPhoto: Bool = true
    ) async throws -> (file: StagedFile, content: Data) {
        let folder = try Folder()
        let picked = PickedFile(isPhoto: isPhoto) { target in
            try content.write(to: target)
            return .init(name: name, mimeType: FileName.mimeType(of: URL(filePath: name)))
        }
        let file = try await picked.stage(at: folder.file("target"), names)
        #expect(try Folder.names(in: folder.url) == ["target"])
        return (file, try Data(contentsOf: file.url))
    }

    private func content(of type: UTType) throws -> Data {
        let data = NSMutableData()
        let context = try #require(
            CGContext(
                data: nil, width: 8, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        )
        let output = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(output, try #require(context.makeImage()), nil)
        try #require(CGImageDestinationFinalize(output))
        return data as Data
    }

    @Test(arguments: [
        ("IMG_0111.HEIC", true, "IMG_0111.jpg"), ("1000012345.heic", true, "Photo.jpeg"), ("", true, "Photo.jpeg"),
        ("Receipt.of.May.heic", false, "Receipt.of.May.jpg"), ("Wrong name.jpg", true, "Wrong name.jpg")
    ])
    func aPhotoOfAnIPhoneBecomesAJPEG(name: String, isPhoto: Bool, title: String) async throws {
        let heic = try #require(Data(base64Encoded: Self.heic, options: .ignoreUnknownCharacters))

        let (file, content) = try await staged(name, heic, isPhoto: isPhoto)

        #expect(file.title == title)
        #expect(file.mimeType == "image/jpeg")
        #expect(file.isDocument == !isPhoto)
        let source = try #require(CGImageSourceCreateWithData(content as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == "public.jpeg")
        let values = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(values[kCGImagePropertyPixelWidth] as? Int == 48)
        #expect(values[kCGImagePropertyOrientation] as? Int == 6, "The photo would lie on its side")
        let exif = values[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] as? String == "2026:05:01 10:20:30")
    }

    @Test
    func aScanInAnotherFormatBecomesAJPEG() async throws {
        let (file, jpeg) = try await staged("Scan.tiff", content(of: .tiff), isPhoto: false)
        #expect(file.title == "Scan.jpg")
        #expect(jpeg.starts(with: [0xFF, 0xD8, 0xFF]))
    }

    /// The server would refuse it later, when the person has gone on.
    @Test
    func aDamagedPhotoIsRefusedAtOnce() async throws {
        let heic = try #require(Data(base64Encoded: Self.heic, options: .ignoreUnknownCharacters))
        let half = heic.prefix(heic.count / 2)
        await #expect(throws: Failure.photoUnreadable) { try await staged("IMG_0111.HEIC", half) }
    }

    /// Whatever the server takes keeps every byte, and so does what is no picture.
    @Test(arguments: [UTType.jpeg, .png, .gif, .pdf])
    func anAcceptedFileStaysAsItIs(type: UTType) async throws {
        let content = type == .pdf ? Data("%PDF-1.4".utf8) : try content(of: type)
        let name = "File.\(type.preferredFilenameExtension ?? "")"

        let (file, kept) = try await staged(name, content)

        #expect(file.title == name)
        #expect(file.mimeType == type.preferredMIMEType)
        #expect(kept == content)
    }
}
