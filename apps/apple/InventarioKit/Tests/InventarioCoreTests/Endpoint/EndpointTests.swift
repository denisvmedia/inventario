import Foundation
import Testing

@testable import InventarioCore

/// The cases that are not in the shared vectors.
struct EndpointTests {
    private func address(_ text: String, isDebug: Bool = false) -> String? {
        (try? Endpoint(text, allowsLocalHTTP: isDebug))?.address
    }

    @Test(arguments: [
        "http://localhost.example.org", "http://localhost.", "http://127.0.0.2", "http://127.1", "http://[::1]:3333",
        "http://0x7f000001", "http://127.0.0.1.example.org", "http://10.0.2.2:3333", "http://example.org"
    ])
    func onlyThisComputerWorksWithoutEncryption(text: String) {
        #expect(address(text, isDebug: true) == nil)
    }

    @Test
    func onlyADebugBuildAllowsThisComputer() {
        #if DEBUG
        let address: String? = "http://localhost:3333/api/v1"
        #else
        let address: String? = nil
        #endif

        #expect((try? Endpoint("http://localhost:3333"))?.address == address)
    }

    @Test(arguments: [
        "https://", "https:///path", "https://example.org:", "https://example.org:-1", "https://example.org:+443",
        "https://example.org:4 43", "https://example.org:٤٤٣", "https://a:b:443", "https:example.org",
        "https://exa mple.org", "https://exam\u{200B}ple.org", "https://example.org/\u{202E}x",
        "https://exa\u{0}mple.org",
        "https://example..org", "https://.example.org", "https://example.org.", "https://example.org,other.org",
        "https://example.org%2eevil.org", "https://example.org\u{FF0F}path", "https://example.org\u{FF20}evil.org",
        "https://person:secret@example.org", "https://@example.org", "https://[::1", "https://[::1]x",
        "https://[zz::1]",
        "https://[fe80::1%25en0]", "https://example.org/a/./b", "https://example.org/ž", "https://example.org/a;b",
        "https://example.org/a=b", "https://https://example.org", "//example.org", "file:///etc/hosts", "javascript://x"
    ])
    func anAmbiguousAddressIsRefused(text: String) {
        #expect(address(text, isDebug: true) == nil)
    }

    @Test(arguments: [
        ("https://[2001:DB8:0:0::1]:8443/x", "https://[2001:db8::1]:8443/x/api/v1"),
        ("https://192.168.1.20", "https://192.168.1.20/api/v1"),
        ("nas:8443", "https://nas:8443/api/v1"),
        ("my_nas.local", "https://my_nas.local/api/v1"),
        ("https://příklad.cz", "https://xn--pklad-zsa96e.cz/api/v1"),
        ("https://example.org/a.b_c~d-e//".dropLast().description, "https://example.org/a.b_c~d-e/api/v1"),
        ("\u{A0}https://example.org\n", "https://example.org/api/v1"),
        ("https://example.org/api/v2/api", "https://example.org/api/v2/api/api/v1")
    ])
    func otherAddressesThatPeopleHave(text: String, expected: String) {
        #expect(address(text) == expected)
    }

    @Test
    func theOriginHasNoPath() throws {
        #expect(try Endpoint("https://example.org:8443/proxy").origin == "https://example.org:8443")
        #expect(try Endpoint("https://example.org:443/proxy").origin == "https://example.org")
    }

    @Test(arguments: [
        ("https://example.org:8443/x", true), ("HTTPS://EXAMPLE.org:8443", true), ("https://example.org/x", false),
        ("http://example.org:8443", false), ("https://example.org.evil.org:8443", false),
        ("https://person@example.org:8443", false), ("https://:x@example.org:8443", false),
        ("https://example%2eorg:8443", false), ("example.org:8443", false), ("/x", false)
    ])
    func aServerOwnsItsOwnOriginOnly(address: String, isOwn: Bool) throws {
        let url = try #require(URL(string: address))

        #expect(try Endpoint("https://example.org:8443").owns(url) == isOwn)
    }

    @Test
    func theUsualPortCanBeWritten() throws {
        #expect(try Endpoint("https://example.org").owns(#require(URL(string: "https://example.org:443/x"))))
    }

    @Test(arguments: [
        "/api/v1/files/download/%2e%2e/%2e%2e/auth/logout", "/api/v1/files/download/files/..%2f..%2fauth",
        "/api/v1/files/download/files/a%5cb", "/api/v1/files/download//x", "/api/v1/files/download/", "/api/v1/files",
        "\\/other.example.org/api/v1/files/download/files/1", "/\\other.example.org/api/v1/files/download/files/1",
        "/api/v1/files/download/files/a b", " /api/v1/files/download/files/1", "api/v1/files/download/files/1",
        "https:/api/v1/files/download/files/1", "https://example.org@evil.org/api/v1/files/download/files/1",
        "/api/v1/files/download/files/%zz", "/API/v1/files/download/files/1"
    ])
    func aLinkThatIsNotPlainIsRefused(link: String) throws {
        #expect(try Endpoint("https://example.org").download(link) == nil)
    }

    @Test
    func aPageHasNoEmptyOrRelativeStep() throws {
        let endpoint = try Endpoint("https://example.org")

        for step in ["", ".", ".."] {
            #expect(throws: Failure.unexpected) { try endpoint.site(["g", step]) }
        }
        #expect(try endpoint.site(["g", "a/b", "ž"]).absoluteString == "https://example.org/g/a%2Fb/%C5%BE")
    }

    @Test
    func aLabelUnderAPathThatLooksLikeAPage() throws {
        let label = try Endpoint("https://example.org/g").label("https://example.org/g/home/areas/1")

        #expect(label == ItemLabel(inventory: "home", target: .area("1")))
    }

    @Test(arguments: [
        ("AbCdEfGhIjKlMnOpQrSt_-", "AbCdEfGhIjKlMnOpQrSt_-"),
        (" https://example.org:8443/proxy/invite/AbCdEfGhIjKlMnOpQrSt/ ", "AbCdEfGhIjKlMnOpQrSt"),
        ("https://example.org:8443/invite/AbCdEfGhIjKlMnOpQrSt", "AbCdEfGhIjKlMnOpQrSt"),
        ("https://example.org/proxy/invite/AbCdEfGhIjKlMnOpQrSt", nil),
        ("http://example.org:8443/proxy/invite/AbCdEfGhIjKlMnOpQrSt", "AbCdEfGhIjKlMnOpQrSt"),
        ("https://example.org:8443/other/invite/AbCdEfGhIjKlMnOpQrSt", "AbCdEfGhIjKlMnOpQrSt"),
        ("https://other.org:8443/proxy/invite/AbCdEfGhIjKlMnOpQrSt", nil),
        ("https://user@example.org:8443/invite/AbCdEfGhIjKlMnOpQrSt", nil),
        ("https://example.org:8443@other.org/invite/AbCdEfGhIjKlMnOpQrSt", nil),
        ("https://example.org:8443/invite", nil), ("https://example.org:8443/invite/%41bCdEfGhIjKlMnOpQrSt%2F", nil),
        ("https://example.org:8443/proxy/invite/short", nil), ("/invite/AbCdEfGhIjKlMnOpQrSt", nil),
        ("AbCdEfGhIjKlMnOpQrS", nil), ("AbCdEfGhIjKlMnOpQrS!", nil), ("", nil)
    ])
    func anInvitationIsATokenOrALinkOfThisServer(text: String, token: String?) throws {
        #expect(try Endpoint("https://example.org:8443/proxy").invitation(text) == token)
    }

    /// One side can lack the encryption, as a server behind a proxy does. The port still has to be the usual one of
    /// its scheme on both sides, or the same.
    @Test(arguments: [
        ("https://example.org", "http://example.org/invite/AbCdEfGhIjKlMnOpQrSt", true),
        ("https://example.org", "http://example.org:443/invite/AbCdEfGhIjKlMnOpQrSt", true),
        ("https://example.org", "http://example.org:80/invite/AbCdEfGhIjKlMnOpQrSt", true),
        ("https://example.org", "http://example.org:8080/invite/AbCdEfGhIjKlMnOpQrSt", false),
        ("https://example.org", "https://example.org:80/invite/AbCdEfGhIjKlMnOpQrSt", false),
        ("https://example.org:80", "http://example.org/invite/AbCdEfGhIjKlMnOpQrSt", true),
        ("https://example.org:8443", "http://example.org/invite/AbCdEfGhIjKlMnOpQrSt", false),
        ("http://localhost", "https://localhost/invite/AbCdEfGhIjKlMnOpQrSt", true),
        ("http://localhost:3333", "https://localhost/invite/AbCdEfGhIjKlMnOpQrSt", false)
    ])
    func anInvitationNamesThePortOfThisServer(server: String, link: String, isOurs: Bool) throws {
        #expect(try Endpoint(server, allowsLocalHTTP: true).invitation(link) == (isOurs ? "AbCdEfGhIjKlMnOpQrSt" : nil))
    }
}
