import UIKit

/// Made-up photos: a symbol on a color for each item.
enum StubCovers {
    private static let symbols = [
        "chair.lounge.fill", "bicycle", "camera.fill", "table.furniture.fill", "lamp.desk.fill", "hammer.fill",
        "refrigerator.fill", "guitars.fill", "headphones", "laptopcomputer", "iphone", "tent.fill", "umbrella.fill"
    ]

    static func jpeg(_ item: Int) -> Data {
        let size = CGSize(width: 400, height: 300)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let hue = CGFloat(item * 47 % 360) / 360
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { context in
            UIColor(hue: hue, saturation: 0.35, brightness: 0.85, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let configuration = UIImage.SymbolConfiguration(pointSize: 130, weight: .medium)
            let color = UIColor(hue: hue, saturation: 0.7, brightness: 0.4, alpha: 1)
            let symbol = UIImage(systemName: symbols[(item - 1) % symbols.count], withConfiguration: configuration)?
                .withTintColor(color, renderingMode: .alwaysOriginal)
            guard let symbol else { return }
            symbol.draw(at: CGPoint(x: (size.width - symbol.size.width) / 2, y: (size.height - symbol.size.height) / 2))
        }
    }
}
