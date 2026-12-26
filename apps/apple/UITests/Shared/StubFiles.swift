import UIKit

/// The made-up files of the items of `StubItems`, with what is in them.
enum StubFiles {
    struct File: Sendable {
        let id: Int
        let title: String
        var type = "image/jpeg"
        var category = "images"
        let content: Data
    }

    private static let docx = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"

    /// The photos of the bicycle, its cover first, and its documents. The numbers choose the pictures in `StubCovers`.
    private static let bicycle: [File] = [
        photo(2, "Bicycle"), photo(14, "Frame number"), photo(27, "Front lamp"), photo(40, "Saddle"),
        photo(53, "Receipt of the shop, photographed"),
        // The scan is an image and no photo of the bicycle.
        File(id: 66, title: "Warranty card, scanned", category: "documents", content: StubCovers.jpeg(66)),
        File(
            id: 901, title: "Manual of the bicycle with everything about its gears", type: "application/pdf",
            category: "documents", content: manual
        ),
        File(id: 902, title: "Insurance.docx", type: docx, category: "documents", content: Data("Damaged".utf8))
    ]

    /// A file of each kind. The colors of the photos tell which part of them is where on the screen.
    private static let camera: [File] = [
        photo(3, "Camera"),
        File(id: 301, title: "Wide", content: ColorChart.jpeg(CGSize(width: 2400, height: 800))),
        File(id: 302, title: "Tall", content: ColorChart.jpeg(CGSize(width: 800, height: 2400))),
        File(
            id: 903, title: "Color chart", type: "application/pdf", category: "documents", content: ColorChart.pdf
        ),
        File(id: 904, title: "Packing list", type: "text/plain", category: "documents", content: list),
        File(id: 905, title: "Shutter", type: "audio/wav", category: "other", content: tone),
        File(id: 906, title: "Firmware", type: "application/zip", category: "other", content: Data("PK".utf8))
    ]

    static func of(_ item: StubItems.Item) -> [File] {
        switch item.id {
        case 2: bicycle
        case 3: camera
        default: item.hasCover ? [photo(item.id, item.name)] : []
        }
    }

    private static func photo(_ id: Int, _ title: String) -> File {
        File(id: id, title: title, content: StubCovers.jpeg(id))
    }

    /// The answer to a request for a file or for its small picture. Nil for a file that does not exist.
    static func answer(_ path: String) -> Reply? {
        let id = path.split(separator: "/").compactMap { Int($0) }.last ?? 1
        let file = (bicycle + camera).first { $0.id == id }
        if path.contains("/thumbnails/") {
            let small: Data? = switch id {
            case 301: ColorChart.jpeg(CGSize(width: 300, height: 100))
            case 302: ColorChart.jpeg(CGSize(width: 100, height: 300))
            default: id < 900 ? StubCovers.jpeg(id) : nil
            }
            return small.map { .whole(200, $0, headers: ["Content-Type: image/jpeg"]) }
        }
        let (content, type) = (file?.content ?? StubCovers.jpeg(id), file?.type ?? "image/jpeg")
        return .whole(200, content, headers: ["Content-Type: \(type)"])
    }

    // MARK: - The contents

    private static let manual: Data = {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            for (number, title) in ["Your bicycle", "Gears", "Brakes", "Lights", "Service"].enumerated() {
                context.beginPage()
                UIColor.white.setFill()
                context.fill(page)
                let head: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 28)]
                let body: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 13)]
                (title as NSString).draw(at: CGPoint(x: 56, y: 64), withAttributes: head)
                let line = "Turn the pedals while you change a gear, and never change two of them at once. "
                (String(repeating: line, count: 24) as NSString)
                    .draw(in: CGRect(x: 56, y: 120, width: 483, height: 600), withAttributes: body)
                ("\(number + 1)" as NSString).draw(at: CGPoint(x: 290, y: 790), withAttributes: body)
            }
        }
    }()

    private static let list = Data(
        ("Packing list\n\n" + (1...120).map { "[ ] \($0). Something that belongs in the bag" }.joined(separator: "\n"))
            .utf8
    )

    /// Two seconds of a quiet tone.
    private static let tone: Data = {
        let rate = 8000, count = 16000
        func number(_ value: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(value >> (8 * $0) & 0xFF) }) }
        var data = Data("RIFF".utf8) + number(36 + count, 4) + Data("WAVEfmt ".utf8) + number(16, 4)
        data += number(1, 2) + number(1, 2) + number(rate, 4) + number(rate, 4) + number(1, 2) + number(8, 2)
        data += Data("data".utf8) + number(count, 4)
        return data + Data((0..<count).map { UInt8(128 + 20 * sin(Double($0) / 4)) })
    }()
}

/// Pictures that say with the color of each point where it is: red grows from left to right, and green from top to
/// bottom.
enum ColorChart {
    static func jpeg(_ size: CGSize) -> Data {
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.preferredRange) = (1, .standard)
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.95) {
            draw(CGRect(origin: .zero, size: size), in: $0.cgContext)
        }
    }

    /// Three pages of the chart.
    static let pdf: Data = {
        let page = CGRect(x: 0, y: 0, width: 600, height: 800)
        // A context for a PDF cannot add one color to another.
        let chart = UIImage(data: jpeg(page.size))
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            for _ in 1...3 {
                context.beginPage()
                chart?.draw(in: page)
            }
        }
    }()

    private static func draw(_ area: CGRect, in context: CGContext) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func fill(_ red: CGFloat, _ green: CGFloat, to end: CGPoint) {
            let colors = [
                CGColor(colorSpace: space, components: [0, 0, 0, 1])!,
                CGColor(colorSpace: space, components: [red, green, 0, 1])!
            ]
            let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1])!
            context.drawLinearGradient(gradient, start: .zero, end: end, options: [])
        }
        context.setFillColor(CGColor(colorSpace: space, components: [0, 0, 0.5, 1])!)
        context.fill(area)
        context.setBlendMode(.plusLighter)
        fill(1, 0, to: CGPoint(x: area.width, y: 0))
        fill(0, 1, to: CGPoint(x: 0, y: area.height))
    }
}
