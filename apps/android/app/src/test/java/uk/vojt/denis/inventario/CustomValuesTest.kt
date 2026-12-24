package uk.vojt.denis.inventario

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/** The form keeps a number and an amount as they were typed. How a draft holds them is in custom-fields.json. */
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
}
