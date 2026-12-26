import Testing

@testable import InventarioCore

/// What the shared cases in oauth-return.json do not have.
struct GrantMarkTests {
    private static let home = "h1-zJAFzFmt52ww1O8ndSUME7pjvBZDFTmljUKVE_9TWBA"

    private func answer(_ grant: String, state: String = "current") throws -> ProviderReturn? {
        ProviderReturn(
            "\(ProviderReturn.scheme):/oauth2redirect?state=\(state)&grant=\(grant)", state: "current",
            server: try Endpoint("https://other.example.test")
        )
    }

    @Test
    func theAddressAndTheStateComeFirst() throws {
        #expect(try answer(Self.home) == .failure(.ssoExpired))
        #expect(try answer(Self.home, state: "other") == nil)
        #expect(try answer(Self.home + ".") == nil)
    }

    /// The forms that the server gives the same hosts.
    @Test(arguments: [
        ("straße.example", "xn--strae-oqa.example"), ("BÜCHER.example", "xn--bcher-kva.example"),
        ("βόλος.example", "xn--nxasmm1c.example"), ("[2001:db8:0:1:1:1:1:1]", "2001:db8:0:1:1:1:1:1"),
        ("[2001:0:0:1:0:0:0:1]", "2001:0:0:1::1"), ("[2001:DB8:0:0:1:0:0:1]", "2001:db8::1:0:0:1"),
        ("[::1]", "::1"), ("[::1.2.3.4]", "::102:304"), ("[::1:2]", "::1:2"), ("[::ffff:102:304]", "1.2.3.4"),
        ("[::ffff:192.168.1.20]", "192.168.1.20"), ("[64:ff9b::1.2.3.4]", "64:ff9b::102:304"),
        ("my_box.Bücher.example", "my_box.xn--bcher-kva.example")
    ])
    func aHostHasOneForm(address: String, host: String) throws {
        #expect(GrantMark.host(of: try Endpoint("https://\(address)")) == host)
    }
}
