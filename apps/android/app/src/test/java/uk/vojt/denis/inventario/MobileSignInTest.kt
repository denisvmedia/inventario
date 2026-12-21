package uk.vojt.denis.inventario

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MobileSignInTest {
    private val callback = "${BuildConfig.APPLICATION_ID}:/oauth2redirect"

    @Test fun onlyAcceptsTheExactCallbackForTheCurrentAttempt() {
        assertEquals(MobileReturn.Grant("valid-grant"), parseMobileReturn("$callback?state=current&grant=valid-grant", "current"))
        assertNull(parseMobileReturn("$callback?state=previous&grant=valid-grant", "current"))
        assertNull(parseMobileReturn("$callback?state=current&state=current&grant=valid-grant", "current"))
        assertNull(parseMobileReturn("$callback?state=current&grant=valid-grant#fragment", "current"))
        assertNull(parseMobileReturn("${BuildConfig.APPLICATION_ID}://other/oauth2redirect?state=current&grant=valid-grant", "current"))
        assertNull(parseMobileReturn("https://example.test/oauth2redirect?state=current&grant=valid-grant", "current"))
    }

    @Test fun identifiesAnExpiredReturnAfterProcessRestart() {
        val state = "a".repeat(43)
        assertEquals(MobileReturn.Grant("valid-grant"), parseMobileReturn("$callback?state=$state&grant=valid-grant", null))
        assertNull(parseMobileReturn("$callback?state=unknown&grant=valid-grant", null))
    }

    @Test fun acceptsOnlyKnownErrorsWithNoGrant() {
        assertEquals(MobileReturn.Error(Failure.SsoCanceled), parseMobileReturn("$callback?state=current&error=canceled", "current"))
        assertNull(parseMobileReturn("$callback?state=current&error=unknown", "current"))
        assertNull(parseMobileReturn("$callback?state=current&error=canceled&grant=valid-grant", "current"))
    }
}
