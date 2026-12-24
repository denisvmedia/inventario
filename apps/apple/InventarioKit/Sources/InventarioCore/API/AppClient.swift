import Foundation

/// The app and the device it runs on, as the server lists them among the sessions of an account.
public struct AppClient: Sendable, Equatable {
    /// The core cannot ask UIKit, so the interface tells it.
    public enum Device: String, Sendable {
        case iPhone, iPad
    }

    public let userAgent: String

    public init(
        app: AppInfo = .current, device: Device,
        system: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) {
        let version = app.version.isEmpty ? "0" : app.version
        userAgent = "Inventario/\(version) (\(device.rawValue); iOS \(system.majorVersion).\(system.minorVersion))"
    }
}
