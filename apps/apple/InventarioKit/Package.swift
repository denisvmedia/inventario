// swift-tools-version: 6.4
import PackageDescription

// The interface runs on the main actor unless a declaration says otherwise. InventarioCore decides that
// per type, because its connections, queues and files work off the main actor.
let interface: [SwiftSetting] = [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "InventarioKit",
    defaultLocalization: "en",
    // macOS is here for the tests of InventarioCore, which run on the Mac itself.
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "InventarioApp", targets: ["InventarioApp"]),
        .library(name: "InventarioAdminApp", targets: ["InventarioAdminApp"])
    ],
    targets: [
        .target(name: "InventarioCore"),
        .target(name: "InventarioApp", dependencies: ["InventarioCore"], swiftSettings: interface),
        .target(
            name: "InventarioAdminApp",
            dependencies: ["InventarioCore", "InventarioApp"],
            swiftSettings: interface
        ),
        .testTarget(name: "InventarioCoreTests", dependencies: ["InventarioCore"]),
        .testTarget(
            name: "InventarioAppTests",
            dependencies: ["InventarioCore", "InventarioApp"],
            swiftSettings: interface
        ),
        .testTarget(
            name: "InventarioAdminAppTests",
            dependencies: ["InventarioCore", "InventarioApp", "InventarioAdminApp"],
            swiftSettings: interface
        )
    ],
    swiftLanguageModes: [.v6]
)
