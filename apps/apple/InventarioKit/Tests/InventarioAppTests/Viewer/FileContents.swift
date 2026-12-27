import Foundation

/// The contents of office files.
nonisolated enum OfficeSample {
    static let damaged = Data("Damaged".utf8)

    /// A Word document with one paragraph.
    static func letter(_ text: String) -> Data {
        let xml = #"<?xml version="1.0" encoding="UTF-8"?>"#
        let schemas = "http://schemas.openxmlformats.org"
        return zip([
            "[Content_Types].xml": """
                \(xml)<Types xmlns="\(schemas)/package/2006/content-types">\
                <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
                <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.\
                wordprocessingml.document.main+xml"/></Types>
                """,
            "_rels/.rels": """
                \(xml)<Relationships xmlns="\(schemas)/package/2006/relationships"><Relationship Id="r1" \
                Type="\(schemas)/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>\
                </Relationships>
                """,
            "word/document.xml": """
                \(xml)<w:document xmlns:w="\(schemas)/wordprocessingml/2006/main"><w:body><w:p><w:r>\
                <w:t>\(text)</w:t></w:r></w:p></w:body></w:document>
                """
        ])
    }

    /// An archive of files that are not compressed.
    static func zip(_ files: KeyValuePairs<String, String>) -> Data {
        var (archive, directory) = (Data(), Data())
        for (name, text) in files {
            let (name, content) = (Data(name.utf8), Data(text.utf8))
            let sizes = number(checksum(content), 4) + number(content.count, 4) + number(content.count, 4)
            // The version, no flags, no compression, no time, and the first day that the format knows.
            let head = number(20, 2) + number(0, 2) + number(0, 2) + number(0, 2) + number(0x21, 2) + sizes
                + number(name.count, 2) + number(0, 2)
            directory += number(0x0201_4B50, 4) + number(20, 2) + head + number(0, 2) + number(0, 2) + number(0, 2)
                + number(0, 4) + number(archive.count, 4) + name
            archive += number(0x0403_4B50, 4) + head + name + content
        }
        let end = number(0x0605_4B50, 4) + number(0, 4) + number(files.count, 2) + number(files.count, 2)
            + number(directory.count, 4) + number(archive.count, 4) + number(0, 2)
        return archive + directory + end
    }

    private static func number(_ value: Int, _ bytes: Int) -> Data {
        Data((0..<bytes).map { UInt8(value >> (8 * $0) & 0xFF) })
    }

    private static func checksum(_ data: Data) -> Int {
        var sum: UInt32 = 0xFFFF_FFFF
        for byte in data {
            sum ^= UInt32(byte)
            for _ in 0..<8 { sum = sum & 1 == 1 ? sum >> 1 ^ 0xEDB8_8320 : sum >> 1 }
        }
        return Int(~sum)
    }
}

nonisolated enum SoundSample {
    /// Two seconds of a quiet tone.
    static let tone: Data = {
        let rate = 8000, count = 16000
        func number(_ value: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(value >> (8 * $0) & 0xFF) }) }
        var data = Data("RIFF".utf8) + number(36 + count, 4) + Data("WAVEfmt ".utf8) + number(16, 4)
        data += number(1, 2) + number(1, 2) + number(rate, 4) + number(rate, 4) + number(1, 2) + number(8, 2)
        data += Data("data".utf8) + number(count, 4)
        return data + Data((0..<count).map { UInt8(128 + 20 * sin(Double($0) / 4)) })
    }()
}
