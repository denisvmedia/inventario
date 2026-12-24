import Foundation
import Testing

@testable import InventarioCore

extension AppClient {
    static let sample = AppClient(
        app: AppInfo(infoDictionary: ["CFBundleShortVersionString": "1.2"]), device: .iPhone,
        system: OperatingSystemVersion(majorVersion: 26, minorVersion: 3, patchVersion: 1)
    )
}

extension Transport {
    static func sample(_ server: StubServer, clock: any Clock<Duration> = ContinuousClock()) throws -> Transport {
        Transport(to: try Endpoint(server.address), client: .sample, clock: clock)
    }
}

extension Call {
    static func sample(
        _ server: StubServer, _ method: HTTPMethod = .get, _ path: String = "/api/v1/things"
    ) throws -> Call {
        Call(method: method, url: try #require(URL(string: server.address + path)))
    }
}
