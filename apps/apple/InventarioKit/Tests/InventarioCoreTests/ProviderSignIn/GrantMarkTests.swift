import Testing

@testable import InventarioCore

/// A sign-in ends only at the server it was started on.
struct GrantMarkTests {
    private static let home = "h1-zJAFzFmt52ww1O8ndSUME7pjvBZDFTmljUKVE_9TWBA"
    private static let books = "h1-lwymtz6vJjCmuNaqWfEGQzu-gLFeP51CevQ2PlvORDY"
    private static let documentation = "h1-Wv0Z6FbRwY0X1gDf0rX1NJkjM5heEmwqlRBHECwe1TY"

    private func answer(_ grant: String, state: String = "current", from server: String) throws -> ProviderReturn? {
        ProviderReturn(
            "\(ProviderReturn.scheme):/oauth2redirect?state=\(state)&grant=\(grant)", state: "current",
            server: try Endpoint(server)
        )
    }

    @Test(arguments: [
        ("https://inventario.example.test", home), ("https://inventario.example.test:8443/box", home),
        ("https://Inventario.Example.TEST", home), ("https://Bücher.example", books),
        ("https://xn--bcher-kva.example", books),
        ("https://my_box.Bücher.example", "h1-Ha1mD1EVPZ1d1SOWDkE-EGFM8yTOeUfCZgOuxlXsDKc"),
        ("https://straße.example", "h1-laa_UMtlJTYd_hs1ViGBeGFUxZzVw24VAwC5w4hTYW8"),
        ("https://192.168.1.20:3333", "h1-VSNUWSght-a3b4fRDAy0_1Ev_tBJ3eDkB2mgvPn1DI0"),
        ("https://[2001:DB8:0:0:0:0:0:1]:8443", documentation), ("https://[2001:db8::1]", documentation)
    ])
    func aGrantOfTheServerIsTakenWhole(server: String, mark: String) throws {
        let grant = mark + "AQvK3pXw8Zc"
        #expect(try answer(grant, from: server) == .grant(Secret(grant)))
        #expect(try answer(grant, from: "https://other.example.test") == .failure(.ssoExpired))
    }

    @Test(arguments: [
        // Of a host under the one of the connection.
        "h1-PmbM6tPTVXGUPUaFvXjtgaB5NwqsdY9PRm-AMqPCsfcAQvK3pXw8Zc",
        // Cut off, without the hash, and with one wrong sign.
        "h1-zJAFzFmt52ww1O8nd", "h1-AQvK3pXw8Zc", "h1-zJAFzFmt52ww1O8ndSUME7pjvBZDFTmljUKVE_9TWBBAQvK3pXw8Zc"
    ])
    func anyOtherMarkEndsTheAttempt(grant: String) throws {
        #expect(try answer(grant, from: "https://inventario.example.test") == .failure(.ssoExpired))
    }

    @Test
    func aGrantOfAnOlderServerHasNoMark() throws {
        #expect(try answer("AQvK3pXw8Zc", from: "https://inventario.example.test") == .grant(Secret("AQvK3pXw8Zc")))
    }

    @Test
    func theAddressAndTheStateComeFirst() throws {
        #expect(try answer(Self.home, state: "other", from: "https://other.example.test") == nil)
        #expect(try answer(Self.home + ".", from: "https://other.example.test") == nil)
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
