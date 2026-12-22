package uk.vojt.denis.inventario

import org.junit.Assert.*
import org.junit.Test

class EndpointTest {
    @Test fun resolvesPortPrefixAndApiExactlyOnce() {
        val expected = "https://inventory.example.org:8443/api/v1"
        assertEquals(expected, Endpoint.parse(" https://inventory.example.org:8443 ", false).display)
        assertEquals(expected, Endpoint.parse("$expected/", false).display)
        assertEquals(expected, Endpoint.parse("inventory.example.org:8443", false).display)
        assertEquals("https://example.org/inventory/api/v1", Endpoint.parse("https://example.org/inventory").display)
    }

    @Test fun rejectsUnsafeAndAmbiguousAddresses() {
        listOf("", "http://example.org", "https://example.org:0", "https://example.org:70000",
            "https://person@example.org", "https://example.org?x=1", "https://example.org#anything",
            "https://example.org/api/v1/api/v1", "https://example.org/foo/../api/v1", "https://example.org/%2f",
            "https://example.org//api/v1", "https://example.org\\@another.example.org",
        ).forEach { value -> assertThrows(value, IllegalArgumentException::class.java) { Endpoint.parse(value, false) } }
    }

    @Test fun labelsAndSignedFilesStayOnTheExactOrigin() {
        val endpoint = Endpoint.parse("https://inventory.example.org:8443")
        assertEquals(ItemLabel("home", "item", false), endpoint.label("https://inventory.example.org:8443/g/home/commodities/item"))
        assertEquals(ItemLabel("home", "area", true), endpoint.label("https://inventory.example.org:8443/g/home/areas/area"))
        val proxy = Endpoint.parse("https://inventory.example.org:8443/proxy")
        assertEquals(ItemLabel("home", "item", false), proxy.label("https://inventory.example.org:8443/g/home/commodities/item"))
        assertEquals(ItemLabel("home", "item", false), proxy.label("https://inventory.example.org:8443/proxy/g/home/commodities/item"))
        assertNull(proxy.label("https://inventory.example.org:8444/g/home/commodities/item"))
        assertNull(endpoint.label("https://inventory.example.org:8444/g/home/commodities/item"))
        assertNull(endpoint.label("https://inventory.example.org:8443/g/home/commodities/a%2fb"))
        assertNull(endpoint.download("https://inventory.example.org:8444/api/v1/files/download/files/item"))
        assertNull(endpoint.download("/api/v1/auth/logout"))
        assertNotNull(endpoint.download("/api/v1/files/download/files/item?sig=example"))
    }

    @Test fun webToolsUseTheConfiguredOriginAndReverseProxyPrefix() {
        val endpoint = Endpoint.parse("https://inventory.example.org:8443/proxy/api/v1")
        assertEquals("https://inventory.example.org:8443/proxy/g/home%20inventory/lent",
            endpoint.site("g", "home inventory", "lent").toString())
        assertEquals("https://inventory.example.org:8443/proxy/settings", endpoint.site("settings").toString())
    }

    @Test fun showsTheAddressAsPeopleTypeIt() {
        assertEquals("home.example", Endpoint.parse("https://home.example/api/v1").label)
        assertEquals("home.example:8443/inventory", Endpoint.parse("home.example:8443/inventory/").label)
        assertEquals("http://10.0.2.2:33450", Endpoint.parse("http://10.0.2.2:33450", allowLocalHttp = true).label)
    }
}
