package uk.vojt.denis.inventario

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/** What the form does while a person types. The rules for a value that is there are in custom-fields.json. */
class CustomValuesTest {
    private val number = Record.of(obj("id" to "number", "type" to "number"))
    private val money = Record.of(obj("id" to "money", "type" to "money"))

    private fun values(entry: JSONObject) = customValues(listOf(number, money), entry, "CZK")
    private fun typedNumber(text: String) = values(obj("number" to obj("typed" to text))).text("number")

    @Test fun aTypedCommaIsTheDecimalPoint() {
        assertEquals("1.234", typedNumber("1,234"))
        assertEquals("1,234", values(obj("number" to obj("value" to "1,234", "currency" to ""))).text("number"))
    }

    @Test fun spacesCountWhenTheNumberIsComplete() {
        assertEquals(listOf("1", "1 2", "1 20", "1200", "1 200 0", "1200000"),
            listOf("1 ", "1 2", "1 20", "1 200", "1 200 0", "1 200 000").map(::typedNumber))
        assertNotNull(number.problem(values(obj("number" to obj("typed" to "10 20")))))
        assertNull(number.problem(values(obj("number" to obj("typed" to "1 200")))))
    }

    @Test fun aClearedAmountHasNoValueAndAClearedCurrencyIsNotReplaced() {
        assertTrue(values(obj("money" to obj("typed" to "", "currency" to "EUR"))).isNull("money"))
        val cleared = values(obj("money" to obj("typed" to "10", "currency" to "")))
        assertTrue(cleared.getJSONObject("money").isNull("currency"))
        assertEquals(R.string.currency_short, money.problem(cleared))
    }

    @Test fun anUnclearAmountOfADraftStaysUnclearWhenItsCurrencyChanges() {
        fun amount(held: JSONObject) = values(obj("money" to held)).getJSONObject("money").run { text("amount") to text("currency") }
        val changed = withCurrency(obj("value" to "1,200", "currency" to "CZK"), "1,200", "EU")
        assertEquals("1,200" to "EU", amount(changed))
        assertEquals("1,200" to "EUR", amount(withCurrency(changed, "1,200", "EUR")))
        assertEquals(R.string.amount_error, money.problem(values(obj("money" to changed))))
        assertEquals("1.200" to "EUR", amount(withCurrency(obj("typed" to "1,200", "currency" to "CZK"), "1,200", "EUR")))
    }

    @Test fun typedValuesAreConvertedWithoutTheListOfFields() {
        val held = obj("a" to obj("typed" to "1 200"), "b" to obj("typed" to "1 200,5", "currency" to "EUR"), "c" to obj("typed" to "", "currency" to "EUR"),
            "d" to withCurrency(obj("amount" to "1,200", "currency" to "CZK"), "1,200", "EUR"), "e" to obj("typed" to "1 2"),
            "f" to obj("value" to "kept", "currency" to ""), "g" to "a text", "number" to obj("typed" to "5"))
        val sent = customValues(listOf(number), held, "CZK")
        assertEquals("1200", sent.get("a"))
        assertEquals("1200.5" to "EUR", sent.getJSONObject("b").run { text("amount") to text("currency") })
        assertTrue(sent.isNull("c"))
        assertEquals("1,200", sent.getJSONObject("d").text("amount"))
        assertEquals("kept", sent.getJSONObject("f").text("value"))
        assertEquals(listOf("a text", "5"), listOf(sent.get("g"), sent.get("number")))
        assertFalse(sent.toString().contains("typed") || sent.toString().contains("drafted"))
        // The form shows an input for each of them, so that a wrong one can be corrected.
        val missing = missingFields(listOf(number), held)
        assertEquals(mapOf("a" to "number", "b" to "money", "c" to "money", "d" to "money", "e" to "number"), missing.associate { it.id to it.text("type") })
        assertEquals(setOf("d", "e"), missing.filter { it.problem(sent) != null }.map { it.id }.toSet())
    }

    @Test fun theLimitsOfLongTextsAndAddresses() {
        fun problem(type: String, text: String) = Record.of(obj("id" to type, "type" to type)).problem(obj(type to text))
        val address = "https://shop.example/".padEnd(2048, 'a')
        assertNull(problem("long_text", "a".repeat(10_000)))
        assertEquals(R.string.length_error, problem("long_text", "a".repeat(10_000) + " "))
        assertNull(problem("url", " $address "))
        assertEquals(R.string.length_error, problem("url", address + "a"))
    }

    @Test fun aLinkOfThisServerCanBecomeAnInvitation() {
        val line = invitationLine(Endpoint.parse("https://home.example"))
        fun problem(text: String) = line.problem(text) != null
        assertTrue(listOf("ht", "https://home", "https://home.example/inv", "https://home.example/invite/abc").all { problem(it) && line.canBecomeValid(it) })
        assertTrue(listOf("home", "https://shop.example", "https://home.example:8443/").all { problem(it) && !line.canBecomeValid(it) })
    }
}
