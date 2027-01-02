import SwiftUI
import Testing
import UIKit

@testable import InventarioApp

@MainActor
struct FilledRowsTests {
    private func size(_ width: CGFloat?, views: Int = 5) -> CGSize {
        let rows = FilledRows(spacing: 8) {
            ForEach(0..<views, id: \.self) { _ in Color.red.frame(minWidth: 90, minHeight: 60) }
        }
        let host = UIHostingController(rootView: rows)
        return host.sizeThatFits(in: CGSize(width: width ?? UIView.noIntrinsicMetric, height: .greatestFiniteMagnitude))
    }

    /// Five buttons of 90 points need 482. In less they take two rows, and in very little one each.
    @Test(arguments: [(600, 60), (384, 128), (180, 332)] as [(CGFloat, CGFloat)])
    func theRowsFollowTheWidth(width: CGFloat, height: CGFloat) {
        #expect(size(width) == CGSize(width: width, height: height))
    }

    /// SwiftUI asks for these sizes, too, and none of them may end the app.
    @Test(arguments: [0, 1, CGFloat.greatestFiniteMagnitude, .infinity])
    func anyWidthHasAnAnswer(width: CGFloat) {
        #expect(size(width).height >= 60)
        _ = size(width, views: 0)
    }
}
