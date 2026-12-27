import UIKit

/// A photo that follows the fingers. The point between two fingers stays between them, and an enlarged photo moves in
/// every direction. At rest, a movement up or down takes the photo out of the viewer.
///
/// It is a `UIScrollView`, because that one keeps the point of a pinch in place, bounces and slows down as everywhere
/// in iOS, and changes nothing in SwiftUI while the fingers move.
final class ZoomView: UIScrollView {
    /// What the viewer has to know. Nothing of this comes in every frame, except `fade`, which stays in UIKit.
    struct Events {
        var tapped: () -> Void = {}
        var enlarged: (Bool) -> Void = { _ in }
        /// A finger has begun to take the photo away, or has let it go back to its place.
        var dragged: (Bool) -> Void = { _ in }
        /// How much of the background is there, from 0 to 1.
        var fade: (CGFloat) -> Void = { _ in }
        /// Where the photo goes when it is let go far enough from its place. Nil when there is no such place.
        var home: (CGRect) -> ViewerSources.Place? = { _ in nil }
        /// The photo is gone.
        var left: () -> Void = {}
    }

    /// How much larger a photo can get than it is when all of it is on the screen, whatever the size of its file.
    static let most: CGFloat = 8
    static let doubleTapped: CGFloat = 2.5
    /// A photo that is let go beyond this part of the height leaves, and so does one that is faster than `flick`.
    private static let threshold: CGFloat = 1 / 7
    private static let flick: CGFloat = 1000

    var events = Events()
    private(set) var isEnlarged = false
    let picture = UIImageView()
    let dragger = UIPanGestureRecognizer()
    private var room = CGSize.zero
    /// Where the finger has taken hold of the photo, from its middle.
    private var hold = CGPoint.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = Self.most
        contentInsetAdjustmentBehavior = .never
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        decelerationRate = .fast
        clipsToBounds = false
        picture.contentMode = .scaleToFill
        picture.accessibilityIgnoresInvertColors = true
        addSubview(picture)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice))
        twice.numberOfTapsRequired = 2
        tap.require(toFail: twice)
        dragger.addTarget(self, action: #selector(dragged))
        dragger.maximumNumberOfTouches = 1
        for recognizer in [tap, twice, dragger] { addGestureRecognizer(recognizer) }
        isAccessibilityElement = true
        accessibilityTraits = [.image, .supportsZoom]
        accessibilityIdentifier = "photo"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("There is no storyboard") }

    /// The first picture is a small one. The sharp one takes its place wherever the fingers have moved it.
    func show(_ image: CGImage) {
        guard picture.image?.cgImage !== image else { return }
        let old = picture.image?.size
        picture.image = UIImage(cgImage: image)
        // The sides of a small picture are rounded, so its shape is not exactly that of the photo.
        if old == nil || !isEnlarged && !isHeld { arrange() }
    }

    private var isHeld: Bool { dragger.state == .began || dragger.state == .changed }

    // MARK: - The place of the photo

    /// Takes over a new size of the window. An enlarged photo keeps its zoom and the part in the middle.
    func fit(_ size: CGSize) {
        guard size != room, size.width > 0, size.height > 0 else { return }
        // The scroll view moves its content when it gets another size, so this comes first.
        let part = isEnlarged ? part(at: CGPoint(x: room.width / 2, y: room.height / 2)) : CGPoint(x: 0.5, y: 0.5)
        room = size
        bounds.size = size
        arrange(with: part)
    }

    /// Lays the photo out in the window, with this part in the middle.
    private func arrange(with part: CGPoint = CGPoint(x: 0.5, y: 0.5)) {
        guard let size = picture.image?.size, size.width > 0, size.height > 0, room != .zero else { return }
        let scale = zoomScale
        zoomScale = 1
        let fit = min(room.width / size.width, room.height / size.height)
        picture.frame = CGRect(x: 0, y: 0, width: size.width * fit, height: size.height * fit)
        contentSize = picture.frame.size
        // An enlarged photo can move until its edges are where they are at rest. With the edges of the screen instead,
        // the top and the bottom of a wide photo would stay out of reach until it is taller than the screen.
        let (side, top) = ((room.width - contentSize.width) / 2, (room.height - contentSize.height) / 2)
        contentInset = UIEdgeInsets(top: top, left: side, bottom: top, right: side)
        zoomScale = scale
        move(part, to: CGPoint(x: room.width / 2, y: room.height / 2))
    }

    /// The part of the photo that is at a point of the window: 0 is its left or upper edge, and 1 the other one.
    private func part(at place: CGPoint) -> CGPoint {
        CGPoint(
            x: (contentOffset.x + place.x) / max(contentSize.width, 1),
            y: (contentOffset.y + place.y) / max(contentSize.height, 1)
        )
    }

    /// Brings a part of the photo to a point of the window, as far as its edges allow it.
    private func move(_ part: CGPoint, to place: CGPoint) {
        let left = part.x * contentSize.width - place.x
        let top = part.y * contentSize.height - place.y
        contentOffset = CGPoint(
            x: min(max(left, -contentInset.left), contentSize.width + contentInset.right - room.width),
            y: min(max(top, -contentInset.top), contentSize.height + contentInset.bottom - room.height)
        )
    }

    /// Puts the photo back to its size at rest.
    func rest() {
        zoomScale = 1
        move(CGPoint(x: 0.5, y: 0.5), to: CGPoint(x: room.width / 2, y: room.height / 2))
    }

    // MARK: - Taps

    @objc private func tapped() { events.tapped() }

    @objc private func tappedTwice(_ tap: UITapGestureRecognizer) {
        zoom(to: isEnlarged ? 1 : Self.doubleTapped, at: tap.location(in: self))
    }

    /// Changes the size of the photo around one of its points.
    func zoom(to scale: CGFloat, at point: CGPoint) {
        // The bounds of a scroll view move with its content.
        let place = CGPoint(x: point.x - bounds.minX, y: point.y - bounds.minY)
        let part = part(at: place)
        // A swipe to the next photo can come before this one is at rest.
        let duration = UIAccessibility.isReduceMotionEnabled ? 0 : 0.3
        UIView.animate(withDuration: duration, delay: 0, options: .allowUserInteraction) {
            self.zoomScale = scale
            self.move(part, to: place)
        }
    }

    override func accessibilityZoomIn(at point: CGPoint) -> Bool {
        zoom(to: min(zoomScale * 2, Self.most), at: convert(point, from: nil))
        return true
    }

    override func accessibilityZoomOut(at point: CGPoint) -> Bool {
        zoom(to: max(zoomScale / 2, 1), at: convert(point, from: nil))
        return true
    }

    // MARK: - Taking the photo away

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === dragger else { return super.gestureRecognizerShouldBegin(recognizer) }
        let speed = dragger.velocity(in: nil)
        return !isEnlarged && !isZooming && abs(speed.y) > abs(speed.x)
    }

    @objc private func dragged() {
        let way = dragger.translation(in: nil)
        switch dragger.state {
        case .began:
            let place = dragger.location(in: nil)
            hold = CGPoint(x: place.x - way.x - room.width / 2, y: place.y - way.y - room.height / 2)
            events.dragged(true)
        case .changed:
            follow(way)
        case .ended:
            let speed = dragger.velocity(in: nil).y
            let isFlick = abs(speed) > Self.flick && speed * way.y > 0
            if abs(way.y) > room.height * Self.threshold || isFlick { goHome() } else { comeBack() }
        case .cancelled, .failed:
            comeBack()
        default:
            break
        }
    }

    /// The photo gets smaller around the finger, down to three quarters.
    private func follow(_ way: CGPoint) {
        let away = min(abs(way.y) / max(room.height, 1) * 2.5, 1)
        let scale = 1 - away / 4
        transform = CGAffineTransform(
            translationX: way.x + hold.x * (1 - scale), y: way.y + hold.y * (1 - scale)
        ).scaledBy(x: scale, y: scale)
        events.fade(1 - away)
    }

    /// The photo leaves the viewer and goes to its place on the page below. It is cut there like the picture that is in
    /// that place, so the two look the same when it arrives.
    private func goHome() {
        guard let window, let frame = superview else { return events.left() }
        let photo = UIImageView(image: picture.image)
        photo.frame = picture.convert(picture.bounds, to: frame)
        photo.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        photo.accessibilityIgnoresInvertColors = true
        frame.addSubview(photo)
        frame.isUserInteractionEnabled = false
        isHidden = true
        let home = UIAccessibility.isReduceMotionEnabled ? nil : events.home(window.bounds)
        UIView.animate(springDuration: 0.35) {
            if let home {
                photo.frame = window.convert(home.frame, to: frame)
                photo.layer.cornerRadius = home.corner
            } else {
                photo.alpha = 0
            }
            events.fade(0)
        } completion: { [events] _ in
            events.left()
        }
    }

    private func comeBack() {
        UIView.animate(springDuration: 0.35) {
            transform = .identity
            events.fade(1)
        } completion: { [self] _ in
            // The finger can have taken it again in the meantime.
            if !isHeld { events.dragged(false) }
        }
    }
}

extension ZoomView: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let isEnlarged = zoomScale > 1.005
        guard isEnlarged != self.isEnlarged else { return }
        self.isEnlarged = isEnlarged
        events.enlarged(isEnlarged)
    }
}

/// Holds a `ZoomView`, which leaves its place while a finger takes the photo away.
final class ZoomFrame: UIView {
    let zoom = ZoomView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(zoom)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("There is no storyboard") }

    override func layoutSubviews() {
        super.layoutSubviews()
        zoom.fit(bounds.size)
        // The frame would mean nothing while a finger moves the photo.
        zoom.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }
}
