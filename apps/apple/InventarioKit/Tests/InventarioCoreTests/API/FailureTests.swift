import Foundation
import Network
import Testing

@testable import InventarioCore

/// The codes of the system that a server on this Mac cannot cause.
struct FailureTests {
    @Test(arguments: [
        (URLError.Code.serverCertificateUntrusted, Failure.certificate), (.serverCertificateHasBadDate, .certificate),
        (.serverCertificateHasUnknownRoot, .certificate), (.serverCertificateNotYetValid, .certificate),
        (.secureConnectionFailed, .certificate), (.clientCertificateRequired, .certificate),
        (.clientCertificateRejected, .certificate), (.appTransportSecurityRequiresSecureConnection, .certificate),
        (.timedOut, .network), (.cannotFindHost, .network), (.cannotConnectToHost, .network),
        (.dnsLookupFailed, .network), (.networkConnectionLost, .network), (.notConnectedToInternet, .network),
        (.internationalRoamingOff, .network), (.dataNotAllowed, .network), (.badServerResponse, .unexpected),
        (.cannotParseResponse, .unexpected), (.fileDoesNotExist, .storage)
    ])
    func anErrorOfTheSystemHasItsFailure(code: URLError.Code, expected: Failure) {
        #expect(Failure(URLError(code)) == expected)
    }

    /// What iOS 26 gives for a refused permission, with a stand-in for the path, which cannot be created.
    @Test
    func aRefusedPermissionForTheLocalNetworkHasAFailureOfItsOwn() {
        struct Path: CustomStringConvertible {
            let description: String
        }
        func error(_ path: String) -> URLError {
            let cause = NSError(
                domain: "kCFErrorDomainCFNetwork", code: -1009,
                userInfo: ["_NSURLErrorNWPathKey": Path(description: path)]
            )
            return URLError(.notConnectedToInternet, userInfo: [NSUnderlyingErrorKey: cause])
        }

        #expect(Failure(error("unsatisfied (Local network prohibited), interface: en0")) == .localNetworkDenied)
        #expect(Failure(error("unsatisfied (No network route)")) == .network)
    }
}
