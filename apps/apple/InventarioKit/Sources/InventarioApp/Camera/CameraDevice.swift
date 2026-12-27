import UIKit

/// The camera as its screen sees it. `DeviceCamera` has the only code that talks to AVFoundation. A simulator has no
/// camera, so tests put a made-up one in its place.
protocol CameraDevice: AnyObject {
    /// Whether there is one at all.
    var isThere: Bool { get }
    var access: CameraAccess { get }
    /// Asks the person for access. The system shows this question only once.
    func ask() async -> Bool

    /// Starts the camera and tells what happens. It stops when nobody reads this any more.
    func run() -> AsyncStream<CameraNews>
    /// Takes a photo and returns it as a JPEG. The next one can begin before this one is there.
    func shoot() async throws -> Data
    func setLight(_ isOn: Bool)
    /// 1 is the view of the main lens.
    func setZoom(_ factor: CGFloat)
    /// Focuses on a place in the view that `makePreview` has made.
    func focus(at place: CGPoint)

    /// The live picture. It is there before the camera runs, so that the first frame can be shown at once.
    func makePreview() -> UIView
}

enum CameraAccess {
    case unasked, granted, denied
}

/// What a running camera tells.
enum CameraNews: Sendable, Equatable {
    /// It shows a picture. It also says so again after an interruption.
    case live(CameraAbilities)
    /// Another app has it, or the system has stopped it.
    case interrupted
    case light(isOn: Bool)
    /// The live picture is turned with the device.
    case turned(isUpright: Bool)
    /// The text of a QR code in view, again and again for as long as it is there.
    case code(String)
}

struct CameraAbilities: Sendable, Equatable {
    var hasLight = false
    /// 1 is the view of the main lens.
    var zoom: ClosedRange<CGFloat> = 1...1
}

extension DeviceCamera {
    /// The camera for a new screen.
    static func make() -> any CameraDevice {
        #if DEBUG
        if let sample = SampleCamera.wanted { return sample }
        #endif
        return DeviceCamera()
    }
}
