import Foundation

/// The name and the version of an app, as its Info.plist states them.
public struct AppInfo: Equatable, Sendable {
    public let name: String
    public let version: String
    public let build: String

    public init(infoDictionary: [String: Any]) {
        name = infoDictionary["CFBundleDisplayName"] as? String ?? ""
        version = infoDictionary["CFBundleShortVersionString"] as? String ?? ""
        build = infoDictionary["CFBundleVersion"] as? String ?? ""
    }

    /// The app this code runs in.
    public static var current: AppInfo {
        AppInfo(infoDictionary: Bundle.main.infoDictionary ?? [:])
    }
}
