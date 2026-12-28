import CoreImage.CIFilterBuiltins
import InventarioCore
import UIKit

nonisolated enum LabelPDF {
    @concurrent
    static func write(_ labels: [PrintLabel], sheet: LabelSheet, skip: Int, to file: URL) async throws {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: sheet.page))
        let images = CIContext(options: [.cacheIntermediates: false])
        var failed = false
        try renderer.writePDF(to: file) { pdf in
            var page = -1
            for (index, label) in labels.enumerated() {
                if Task.isCancelled { return }
                let position = sheet.position(index, skipping: skip)
                if position.page != page {
                    pdf.beginPage()
                    page = position.page
                }
                let drawn = autoreleasepool {
                    draw(label, in: position.frame, letter: sheet == .letter, context: images)
                }
                if !drawn {
                    failed = true
                    return
                }
            }
        }
        try Task.checkCancellation()
        if failed { throw Failure.label }
    }

    private static func draw(_ label: PrintLabel, in frame: CGRect, letter: Bool, context: CIContext) -> Bool {
        let generator = CIFilter.qrCodeGenerator()
        generator.message = Data(label.address.absoluteString.utf8)
        generator.correctionLevel = "M"
        guard let code = generator.outputImage,
              let image = context.createCGImage(code, from: code.extent) else { return false }

        let inset = letter ? 5.8 : 3.0 * 72 / 25.4
        let box = frame.insetBy(dx: inset, dy: inset)
        let square = CGRect(origin: box.origin, size: CGSize(width: box.height, height: box.height))
        // Preserve the square modules and a white quiet zone at any printer resolution.
        let margin = square.width * 4 / (code.extent.width + 8)
        UIGraphicsGetCurrentContext()?.interpolationQuality = .none
        UIImage(cgImage: image).draw(in: square.insetBy(dx: margin, dy: margin))

        let sizes: [CGFloat] = letter ? [10, 7, 6] : [13, 8.5, 7]
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let left = square.maxX + inset
        var top = box.minY
        for (index, text) in label.lines.enumerated() where !text.isEmpty {
            let font = UIFont.systemFont(ofSize: sizes[index], weight: index == 0 ? .bold : .regular)
            let rect = CGRect(x: left, y: top, width: box.maxX - left, height: ceil(font.lineHeight))
            let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            (line as NSString).draw(in: rect, withAttributes: [.font: font, .paragraphStyle: style])
            top += rect.height + 2
        }
        return true
    }
}
