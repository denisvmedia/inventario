import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// Leaves a pull down to the refresh. The zoom out of the list closes the page on the same movement, and SwiftUI has no
/// option for that. So the recognizer of the zoom waits until this one knows where a touch goes, and loses each touch
/// that goes down. It gets all others, because a swipe to the side goes back through it, too.
///
/// Where iOS has no recognizer of that name, this changes nothing: a pull from the top closes the page, and all other
/// touches work. `PullToRefreshTests` fails there.
struct PullToRefresh: UIGestureRecognizerRepresentable {
    func makeUIGestureRecognizer(context: Context) -> Watch {
        let watch = Watch()
        watch.delaysTouchesEnded = false
        return watch
    }

    /// Looks where a touch goes first, and recognizes nothing.
    final class Watch: UIGestureRecognizer {
        static let zoom = "com.apple.UIKit.ZoomInteractiveDismissSwipeDown"
        /// How far a finger goes before its direction counts, in points. The first movement is often a little one to
        /// the side. A scroll view waits as long.
        private static let slack: CGFloat = 10
        private var start: CGPoint?

        override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool { other.name == Self.zoom }

        /// A pull can start on a button, which takes the touch first.
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if start == nil, touches.count == 1 {
                start = touches.first?.location(in: nil)
            } else {
                state = .failed
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let start, let place = touches.first?.location(in: nil) else { return }
            let way = CGVector(dx: place.x - start.x, dy: place.y - start.y)
            guard hypot(way.dx, way.dy) >= Self.slack else { return }
            if way.dy > abs(way.dx) { endZoom() }
            state = .failed
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }

        override func reset() { start = nil }

        private func endZoom() {
            var view = view
            while let current = view {
                for other in current.gestureRecognizers ?? [] where other.name == Self.zoom {
                    // This drops the present touch and waits for the next one.
                    other.isEnabled = false
                    other.isEnabled = true
                }
                view = current.superview
            }
        }
    }
}
