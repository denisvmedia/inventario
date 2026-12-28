import InventarioCore
import UIKit

nonisolated struct InsurancePDF {
    struct Field {
        let label: String
        let value: String

        init(_ label: LocalizedStringResource, _ value: String?) {
            self.label = String(localized: label)
            self.value = value ?? ""
        }
    }

    struct Row {
        let name: String
        let fields: [Field]
        let photos: [CGImage]
    }

    let title: String
    let subtitle: String
    let footer: String
    let totals: [Field]
    let items: [Row]
    let large: Bool

    @concurrent
    func write(to file: URL) async throws {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: LabelSheet.a4Paper.page))
        try renderer.writePDF(to: file) { pdf in
            var page = ReportPage(pdf: pdf, footer: footer)
            page.start()
            page.heading(title, subtitle: subtitle, totals: totals)
            for item in items {
                if Task.isCancelled { return }
                autoreleasepool { page.draw(item, large: large) }
            }
        }
        try Task.checkCancellation()
    }
}

/// All dimensions are in points. Reserve the footer when deciding whether the next item fits.
private nonisolated struct ReportPage {
    private static let size = LabelSheet.a4Paper.page
    private static let margin: CGFloat = 42
    private static let width = size.width - 2 * margin
    private static let bottom = size.height - 52
    private static let muted = UIColor(white: 0.35, alpha: 1)
    private var cursor = margin
    private var number = 0
    private let pdf: UIGraphicsPDFRendererContext
    private let footer: String

    init(pdf: UIGraphicsPDFRendererContext, footer: String) {
        self.pdf = pdf
        self.footer = footer
    }

    mutating func start() {
        pdf.beginPage()
        number += 1
        cursor = Self.margin
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 9), .foregroundColor: Self.muted, .paragraphStyle: style
        ]
        let frame = CGRect(x: Self.margin, y: Self.bottom + 16, width: Self.width - 40, height: 13)
        (footer as NSString).draw(in: frame, withAttributes: attributes)
        (String(number) as NSString).draw(at: CGPoint(x: frame.maxX + 14, y: frame.minY), withAttributes: attributes)
    }

    private mutating func room(_ height: CGFloat) {
        if cursor > Self.margin && cursor + height > Self.bottom { start() }
    }

    mutating func heading(_ title: String, subtitle: String, totals: [InsurancePDF.Field]) {
        write(Line(title, width: Self.width, font: .boldSystemFont(ofSize: 20)))
        write(Line(subtitle, width: Self.width, color: Self.muted))
        cursor += 12
        for total in totals {
            let key = Line(total.label, width: Self.width / 2)
            let value = Line(total.value, width: Self.width / 2, font: .boldSystemFont(ofSize: 11))
            let height = max(key.height, value.height)
            room(height)
            key.draw(at: Self.margin, y: cursor)
            value.draw(at: Self.size.width / 2, y: cursor)
            cursor += height + 5
        }
        cursor += 8
    }

    mutating func draw(_ item: InsurancePDF.Row, large: Bool) {
        let side: CGFloat = 92
        let beside = !large && !item.photos.isEmpty
        let inset = beside ? side + 14 : 0
        let width = Self.width - inset
        let name = Line(item.name, width: width, font: .boldSystemFont(ofSize: 13))
        let fields = item.fields.map { field in
            (Line(field.label, width: 118, color: Self.muted), Line(field.value, width: width - 124))
        }
        let text = fields.reduce(name.height + 5) { $0 + max($1.0.height, $1.1.height) + 4 }
        let photos = item.photos.dropFirst(beside ? 1 : 0)
        let columns = large ? 1 : 5
        let height: CGFloat = large ? 310 : side
        let rows = (photos.count + columns - 1) / columns
        let body = max(text, beside ? side : 0) + 18
        let full = body + CGFloat(rows) * (height + 8)
        // A gallery longer than a page can continue on another one. Keep the facts together in that case.
        room(full <= Self.bottom - Self.margin ? full : body)
        pdf.cgContext.setFillColor(UIColor(white: 0.8, alpha: 1).cgColor)
        pdf.cgContext.fill(CGRect(x: Self.margin, y: cursor, width: Self.width, height: 0.7))
        cursor += 9
        let top = cursor
        let first = number
        if beside, let photo = item.photos.first { picture(photo, x: Self.margin, width: side, height: side) }
        write(name, inset: inset)
        for (key, value) in fields {
            room(min(Self.bottom - Self.margin, max(key.height, value.height)))
            key.draw(at: Self.margin + inset, y: cursor)
            let before = cursor
            let page = number
            write(value, inset: inset + 124)
            if page == number { cursor = max(cursor, before + key.height + 4) }
        }
        if beside && first == number { cursor = max(cursor, top + side) }
        for (index, photo) in photos.enumerated() {
            let column = index % columns
            if column == 0 {
                room(height + 8)
                cursor += 8
            }
            let cell = (Self.width + 8) / CGFloat(columns) - 8
            picture(photo, x: Self.margin + CGFloat(column) * (cell + 8), width: cell, height: height)
            if column == columns - 1 || index == photos.count - 1 { cursor += height }
        }
        cursor += 9
    }

    private func picture(_ photo: CGImage, x left: CGFloat, width: CGFloat, height: CGFloat) {
        let scale = min(width / CGFloat(photo.width), height / CGFloat(photo.height))
        let size = CGSize(width: CGFloat(photo.width) * scale, height: CGFloat(photo.height) * scale)
        let origin = CGPoint(x: left + (width - size.width) / 2, y: cursor + (height - size.height) / 2)
        UIImage(cgImage: photo).draw(in: CGRect(origin: origin, size: size))
    }

    private mutating func write(_ line: Line, inset: CGFloat = 0) {
        for part in line.fitting(Self.bottom - Self.margin) {
            room(part.height)
            part.draw(at: Self.margin + inset, y: cursor)
            cursor += part.height + 4
        }
    }
}

/// Measure with the same font and line breaking as the drawing. Very long notes can span several pages.
private nonisolated struct Line {
    let text: NSAttributedString
    let width: CGFloat
    let height: CGFloat

    init(_ value: String, width: CGFloat, font: UIFont = .systemFont(ofSize: 10), color: UIColor = .black) {
        self.init(NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: color]), width)
    }

    private init(_ text: NSAttributedString, _ width: CGFloat) {
        self.text = text
        self.width = width
        let box = CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        height = ceil(text.boundingRect(with: box, options: .usesLineFragmentOrigin, context: nil).height)
    }

    func draw(at left: CGFloat, y cursor: CGFloat) {
        text.draw(
            with: CGRect(x: left, y: cursor, width: width, height: height),
            options: .usesLineFragmentOrigin, context: nil
        )
    }

    func fitting(_ maximum: CGFloat) -> [Line] {
        guard height > maximum, text.length > 1 else { return [self] }
        let string = text.string as NSString
        let middle = string.rangeOfComposedCharacterSequence(at: text.length / 2).location
        guard middle > 0 else { return [self] }
        return [NSRange(location: 0, length: middle), NSRange(location: middle, length: text.length - middle)]
            .flatMap { Line(text.attributedSubstring(from: $0), width).fitting(maximum) }
    }
}
