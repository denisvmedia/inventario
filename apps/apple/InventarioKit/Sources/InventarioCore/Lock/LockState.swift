import Foundation

/// The lock as the device keeps it. Without the key of this device, nobody gets the PIN out of `proof`.
struct LockState: Sendable, Equatable, Codable, Confidential {
    let salt: Data
    let proof: Data
    /// How many digits the PIN has.
    let digits: Int
    /// After how many minutes away the app asks for the PIN again.
    var minutes = LockRules.usualDelay
    var usesBiometrics = false
    /// How many wrong PINs there were in a row.
    var misses = 0
    /// When the next PIN is accepted, in milliseconds since the start of the device.
    var until = 0
}
