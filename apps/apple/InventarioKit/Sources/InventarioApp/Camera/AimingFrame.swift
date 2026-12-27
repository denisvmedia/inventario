import SwiftUI

/// Marks that show where to hold the item, or a square for a label.
struct AimingFrame: View {
    let isForLabel: Bool

    var body: some View {
        GeometryReader { picture in
            let side = min(picture.size.width, picture.size.height) * 0.62
            Corners()
                .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                .shadow(color: .black.opacity(0.3), radius: 3)
                .frame(
                    width: isForLabel ? side : picture.size.width * 0.82,
                    height: isForLabel ? side : picture.size.height * 0.72
                )
                .position(x: picture.size.width / 2, y: picture.size.height / 2)
                .animation(.snappy, value: isForLabel)
        }
        .allowsHitTesting(false)
    }

    private nonisolated struct Corners: Shape {
        private static let (radius, arm): (CGFloat, CGFloat) = (22, 38)

        func path(in rect: CGRect) -> Path {
            var path = Path()
            for (right, down) in [(1, 1), (-1, 1), (-1, -1), (1, -1)] as [(CGFloat, CGFloat)] {
                let corner = CGPoint(x: right > 0 ? rect.minX : rect.maxX, y: down > 0 ? rect.minY : rect.maxY)
                func point(_ across: CGFloat, _ along: CGFloat) -> CGPoint {
                    CGPoint(x: corner.x + right * across, y: corner.y + down * along)
                }
                path.move(to: point(0, Self.arm))
                path.addLine(to: point(0, Self.radius))
                path.addQuadCurve(to: point(Self.radius, 0), control: corner)
                path.addLine(to: point(Self.arm, 0))
            }
            return path
        }
    }
}

/// Shows for a moment where the camera focuses.
struct FocusRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isClose = false

    var body: some View {
        Circle()
            .stroke(.white, lineWidth: 2)
            .shadow(color: .black.opacity(0.4), radius: 2)
            .frame(width: 72, height: 72)
            .scaleEffect(isClose || reduceMotion ? 1 : 1.35)
            .onAppear { withAnimation(.snappy(duration: 0.2)) { isClose = true } }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
