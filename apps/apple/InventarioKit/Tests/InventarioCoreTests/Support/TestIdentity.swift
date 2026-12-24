import Foundation
import Network
import Security

/// The identity of a server for 127.0.0.1 that has signed its certificate itself. It is in no Keychain.
enum TestIdentity {
    /// The public point and the private number of a key that is only used here.
    private static let key = """
        BOIRj9Ka7Hyfo0SE9+KQ9+L3Q0uzbEuEhIYCnBd8q3IsC7FR2EzL3ZdKEpK6URaHWhHuXPW+0FUl1NsIGVZKF94Q/HRTin0Ppi45\
        Ah2SJkg78dmZ7ndpJmHWrxc4cIHCtA==
        """

    private static let certificate = """
        MIIBfzCCASSgAwIBAgIUMJ7/DzAzi2oeuNaV/MSCJUv4Uo8wCgYIKoZIzj0EAwIwFjEUMBIGA1UEAwwLVGVzdCBzZXJ2ZXIwIBcN\
        MjYxMjI0MTMzODAyWhgPMjEyNjExMzAxMzM4MDJaMBYxFDASBgNVBAMMC1Rlc3Qgc2VydmVyMFkwEwYHKoZIzj0CAQYIKoZIzj0D\
        AQcDQgAE4hGP0prsfJ+jRIT34pD34vdDS7NsS4SEhgKcF3yrciwLsVHYTMvdl0oSkrpRFodaEe5c9b7QVSXU2wgZVkoX3qNOMEww\
        HQYDVR0OBBYEFCDTmj8iuBNPpFL2u0ISrdqg2s5lMA8GA1UdEwEB/wQFMAMBAf8wGgYDVR0RBBMwEYcEfwAAAYIJbG9jYWxob3N0\
        MAoGCCqGSM49BAMCA0kAMEYCIQDYiGM4eeuI0afR4O2P/erkOfIDnHZf4BhAZhJ+1ksyhAIhAI3fauSnFQeajZV8E1heM/aGr3VL\
        CGOdq7RBnkZYLKAS
        """

    struct Unusable: Error {}

    static func options() throws -> NWProtocolTLS.Options {
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyClass: kSecAttrKeyClassPrivate
        ]
        guard let keyData = Data(base64Encoded: key), let certificateData = Data(base64Encoded: certificate),
            let key = SecKeyCreateWithData(keyData as CFData, attributes as CFDictionary, nil),
            let certificate = SecCertificateCreateWithData(nil, certificateData as CFData),
            let identity = SecIdentityCreate(nil, certificate, key), let secured = sec_identity_create(identity)
        else { throw Unusable() }
        let options = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(options.securityProtocolOptions, secured)
        return options
    }
}
