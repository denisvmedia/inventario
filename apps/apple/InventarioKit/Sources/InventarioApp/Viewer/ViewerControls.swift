/// Whether the bars of the viewer are in sight.
///
/// Nothing covers a photo that gets larger, until a tap brings the bars back. A photo that is at rest again has them
/// again, unless it had none before. Each file starts with them.
struct ViewerControls: Equatable {
    private(set) var areShown = true
    private(set) var isEnlarged = false
    private var areHiddenByZoom = false

    mutating func tap() { areShown.toggle() }

    mutating func enlarge(_ isEnlarged: Bool) {
        self.isEnlarged = isEnlarged
        if isEnlarged, areShown {
            (areShown, areHiddenByZoom) = (false, true)
        } else if !isEnlarged, areHiddenByZoom {
            (areShown, areHiddenByZoom) = (true, false)
        }
    }

    /// Another file has come to rest.
    mutating func turn() { self = ViewerControls() }
}
