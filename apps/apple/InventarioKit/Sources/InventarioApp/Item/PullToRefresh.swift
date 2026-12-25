import SwiftUI
import UIKit

/// Leaves a pull down to the refresh. The zoom out of the list closes the page on the same movement, and SwiftUI has no
/// option for that, so the recognizer of the zoom is off on this page. The back button, the swipe from the side and
/// the pinch go back as ever.
///
/// The system adds that recognizer after the page has appeared. This one only looks for it when a finger comes down,
/// and takes no touch itself. If a version of iOS has another name for it, `testAPullLoadsTheItemAgainAndKeepsItsPage`
/// fails there.
struct PullToRefresh: UIGestureRecognizerRepresentable {
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Watch { Watch() }

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let recognizer = UITapGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    final class Watch: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = recognizer.view
            while let current = view {
                for other in current.gestureRecognizers ?? []
                where other.name == "com.apple.UIKit.ZoomInteractiveDismissSwipeDown" {
                    other.isEnabled = false
                }
                view = current.superview
            }
            return false
        }
    }
}
