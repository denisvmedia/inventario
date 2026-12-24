/// What a program with an access token may do.
public enum TokenScope: String, CaseIterable, Sendable {
    case readOnly = "read_only"
    case readWrite = "read_write"
    /// Delivers documents and does nothing else.
    case intake
}
