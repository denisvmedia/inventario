#if DEBUG
import CoreImage.CIFilterBuiltins
import InventarioCore
import UIKit

/// Stands in for the camera of the device, which a simulator does not have, with made-up things in front of it. A test
/// starts the app with the argument `-inventario-sample-camera` and, after it, one of these:
///
/// - `on`: the camera works
/// - `denied`: the person has refused the access
/// - `missing`: there is no camera
/// - the texts of QR codes with spaces between them. Each tap on the picture shows the next one.
final class SampleCamera: CameraDevice {
    private static let argument = "-inventario-sample-camera"

    /// Nil when the app has the camera of the device.
    static var wanted: SampleCamera? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let place = arguments.firstIndex(of: argument) else { return nil }
        return SampleCamera(arguments.dropFirst(place + 1).first ?? "on")
    }

    let isThere: Bool
    private(set) var access: CameraAccess
    private let codes: [String]
    /// The code in view.
    private var code: Int?
    private var count = 0
    private var news: AsyncStream<CameraNews>.Continuation?
    private weak var preview: UIImageView?

    init(_ kind: String) {
        isThere = kind != "missing"
        access = kind == "denied" ? .denied : .granted
        codes = kind.contains("/") ? kind.split(separator: " ").map(String.init) : []
    }

    func ask() async -> Bool { access == .granted }

    func run() -> AsyncStream<CameraNews> {
        let (stream, news) = AsyncStream.makeStream(of: CameraNews.self)
        self.news = news
        news.yield(.live(CameraAbilities(hasLight: true, zoom: 0.5...10)))
        let work = Task {
            // A real camera tells about a code as long as it is in view.
            while (try? await Task.sleep(for: .milliseconds(200))) != nil {
                if let code { news.yield(.code(codes[code])) }
            }
        }
        news.onTermination = { _ in work.cancel() }
        return stream
    }

    func shoot() async throws -> Data {
        count += 1
        let thing = Self.thing(count - 1)
        // As long as a camera needs for it.
        try await Task.sleep(for: .milliseconds(150))
        return UIGraphicsImageRenderer(size: Self.size, format: Self.format)
            .jpegData(withCompressionQuality: 0.8) { Self.draw(thing, code: nil, in: $0.cgContext) }
    }

    func setLight(_ isOn: Bool) { news?.yield(.light(isOn: isOn)) }

    func setZoom(_ factor: CGFloat) {
        preview?.layer.transform = CATransform3DMakeScale(factor, factor, 1)
    }

    func focus(at place: CGPoint) {
        guard !codes.isEmpty else { return }
        code = code.map { ($0 + 1) % codes.count } ?? 0
        show()
    }

    func makePreview() -> UIView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFill
        preview = view
        show()
        let frame = UIView()
        frame.clipsToBounds = true
        view.frame = frame.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        frame.addSubview(view)
        return frame
    }

    private func show() {
        let link = code.map { codes[$0] }
        preview?.image = UIGraphicsImageRenderer(size: Self.size, format: Self.format).image {
            Self.draw(Self.thing(0), code: link, in: $0.cgContext)
        }
    }

    // MARK: - The things

    private static let size = CGSize(width: 900, height: 1200)

    private static var format: UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return format
    }

    /// A symbol and the hue of the wall behind it.
    private static func thing(_ number: Int) -> (symbol: String, hue: CGFloat) {
        let symbols = ["cup.and.saucer.fill", "tag.fill", "shippingbox.fill", "doc.text.fill", "lamp.desk.fill"]
        return (symbols[number % symbols.count], [0.58, 0.09, 0.33, 0.78, 0.5][number % symbols.count])
    }

    private static func draw(_ thing: (symbol: String, hue: CGFloat), code: String?, in context: CGContext) {
        let whole = CGRect(origin: .zero, size: size)
        UIColor(hue: thing.hue, saturation: 0.25, brightness: 0.62, alpha: 1).setFill()
        context.fill(whole)
        UIColor(hue: 0.08, saturation: 0.45, brightness: 0.45, alpha: 1).setFill()
        context.fill(CGRect(x: 0, y: 800, width: 900, height: 400))
        if let code {
            UIColor.white.setFill()
            UIBezierPath(roundedRect: CGRect(x: 230, y: 380, width: 440, height: 440), cornerRadius: 24).fill()
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(code.utf8)
            guard let image = filter.outputImage, let picture = CIContext().createCGImage(image, from: image.extent)
            else { return }
            context.interpolationQuality = .none
            context.draw(picture, in: CGRect(x: 270, y: 420, width: 360, height: 360))
        } else {
            let look = UIImage.SymbolConfiguration(pointSize: 330, weight: .regular)
            let symbol = UIImage(systemName: thing.symbol, withConfiguration: look)?
                .withTintColor(UIColor(hue: thing.hue, saturation: 0.1, brightness: 0.95, alpha: 1))
            let place = symbol?.size ?? .zero
            symbol?.draw(at: CGPoint(x: (900 - place.width) / 2, y: 830 - place.height))
        }
    }
}
#endif
