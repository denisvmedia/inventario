/// A value whose content stays out of logs, error texts and crash reports. Its description is the name of its type,
/// and a mirror of it is empty.
public protocol Confidential: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {}

extension Confidential {
    public var description: String { "\(Self.self)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

/// A password or a token.
public struct Secret: Sendable, Hashable, Confidential {
    let value: String

    public init(_ value: String) {
        self.value = value
    }
}
