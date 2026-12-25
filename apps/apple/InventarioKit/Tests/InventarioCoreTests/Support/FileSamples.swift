import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import InventarioCore

extension FileCache {
    /// The cache of the inventory "home". Its clock stands still.
    static func sample(
        _ server: StubServer, in folder: URL, memory: Int = 64 << 20, session: Session? = .sample(),
        keeper: (any SessionKeeper)? = nil, clock: any Clock<Duration> = TestClock(), hasNoDataLimit: Bool = false
    ) throws -> FileCache {
        let connection = try Connection.sample(server, session: session, keeper: keeper)
        return FileCache(
            in: folder, for: "home", from: connection, memory: memory, clock: clock,
            hasNoDataLimit: { hasNoDataLimit }
        )
    }
}

enum Links {
    static func thumbnail(_ fileID: String, _ size: String = "small", signature: String = "fresh") -> String {
        "/api/v1/files/download/thumbnails/\(fileID)/\(size)?sig=\(signature)"
    }

    static func original(_ fileID: String, signature: String = "fresh") -> String {
        "/api/v1/files/download/files/\(fileID)?sig=\(signature)"
    }

    /// What the server says about one file, with links that have this signature.
    static func answer(_ fileID: String, signature: String = "fresh") -> String {
        let sizes = ["small", "medium", "large"].map { "\"\($0)\": \"\(thumbnail(fileID, $0, signature: signature))\"" }
        return """
            {"id": "\(fileID)", "type": "files", "attributes": {"mime_type": "image/jpeg"}, "meta": {"signed_urls":
             {"\(fileID)": {"url": "\(original(fileID, signature: signature))",
              "thumbnails": {\(sizes.joined(separator: ", "))}}}}}
            """
    }
}

extension ItemCover {
    static func sample(_ fileID: String = "photo", signature: String = "fresh") -> ItemCover {
        ItemCover(
            fileID: fileID,
            thumbnails: Thumbnails(
                small: Links.thumbnail(fileID, "small", signature: signature),
                medium: Links.thumbnail(fileID, "medium", signature: signature),
                large: Links.thumbnail(fileID, "large", signature: signature)
            )
        )
    }
}

extension InventarioCore.Attachment {
    /// A file as a list has it. The server says that it has 0 bytes when it does not know the size.
    static func sample(
        _ fileID: String = "photo", type: String = "image/jpeg", size: Int = 0, signature: String = "fresh"
    ) throws -> InventarioCore.Attachment {
        let answer = """
            {"data": [{"id": "\(fileID)", "title": "Title", "mime_type": "\(type)", "size_bytes": \(size)}],
             "meta": {"signed_urls": {"\(fileID)": {"url": "\(Links.original(fileID, signature: signature))"}}}}
            """
        return try #require(try InventarioCore.Attachment.list(in: JSONValue(json: Data(answer.utf8))).first)
    }
}

extension Reply {
    static func picture(_ data: Data = Picture.jpeg()) -> Reply {
        whole(200, data, headers: ["Content-Type: image/jpeg"])
    }

    /// Sends the content in two parts and does not say its length. When it is cut off, the connection ends after the
    /// first part.
    static func parts(_ data: Data = Picture.jpeg(), isCutOff: Bool = false) -> Reply {
        func part(_ data: Data) -> Data {
            Data("\(String(data.count, radix: 16))\r\n".utf8) + data + Data("\r\n".utf8)
        }
        let head = "HTTP/1.1 200 OK\r\nContent-Type: image/jpeg\r\nTransfer-Encoding: chunked\r\n\r\n"
        let start = Data(head.utf8) + part(data.prefix(data.count / 2))
        guard !isCutOff else { return Reply(parts: [.bytes(start), .end]) }
        return Reply(parts: [.bytes(start + part(data.suffix(from: data.count / 2)) + part(Data()))])
    }

    /// What the server sends while it makes a thumbnail: a picture that the system can read.
    static let placeholder = whole(200, Picture.data(.gif), headers: ["Content-Type: image/gif"])
}

enum Picture {
    /// A picture whose upper left quarter is red. The rest is blue.
    static func make(width: Int = 40, height: Int = 30) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        // The origin of a context is at the bottom.
        context.fill(CGRect(x: 0, y: height / 2, width: width / 2, height: height - height / 2))
        return context.makeImage()!
    }

    /// `orientation` is the one of EXIF: how a camera was held.
    static func jpeg(width: Int = 40, height: Int = 30, orientation: Int = 1) -> Data {
        data(.jpeg, width: width, height: height, orientation: orientation)
    }

    static func data(_ type: UTType, width: Int = 40, height: Int = 30, orientation: Int = 1) -> Data {
        let data = NSMutableData()
        let output = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        let properties = [kCGImagePropertyOrientation: orientation] as CFDictionary
        CGImageDestinationAddImage(output, make(width: width, height: height), properties)
        CGImageDestinationFinalize(output)
        return data as Data
    }
}

extension CGImage {
    /// Whether the pixel in the middle of a quarter is red.
    func isRed(right: Bool, bottom: Bool) -> Bool {
        let place = CGRect(
            x: right ? width * 3 / 4 : width / 4, y: bottom ? height * 3 / 4 : height / 4, width: 1, height: 1
        )
        var pixel: [UInt8] = [0, 0, 0, 0]
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.draw(cropping(to: place)!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel[0] > 150 && pixel[2] < 100
    }
}
