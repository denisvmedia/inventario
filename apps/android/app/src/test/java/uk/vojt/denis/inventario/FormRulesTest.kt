package uk.vojt.denis.inventario

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class FormRulesTest {
    @Test fun acceptsAmountsTheWayPeopleTypeThem() {
        listOf("", "0", "1200", "1 200,50", "1\u00a0200", "19.99").forEach { assertTrue(it, it.isAmount()) }
        listOf("-1", "abc", "1,234.56", "12 CZK").forEach { assertFalse(it, it.isAmount()) }
        assertEquals("1200.50", "1 200,50".asAmount())
    }

    @Test fun checksOnlyTheLinesThatAreShown() {
        val lines = listOf(FormLine("name", 0, required = true), FormLine("site", 0, Input.Url),
            FormLine("mail", 0, Input.Email), FormLine("days", 0, Input.Number, required = true, shown = { it["repeat"] == "true" }))
        assertTrue(formIsValid(lines, mapOf("name" to "Shop")))
        assertFalse(formIsValid(lines, mapOf("name" to " ")))
        assertFalse(formIsValid(lines, mapOf("name" to "Shop", "site" to "shop")))
        assertTrue(formIsValid(lines, mapOf("name" to "Shop", "site" to "https://shop.example")))
        assertFalse(formIsValid(lines, mapOf("name" to "Shop", "mail" to "@shop")))
        assertFalse(formIsValid(lines, mapOf("name" to "Shop", "repeat" to "true")))
        assertFalse(formIsValid(lines, mapOf("name" to "Shop", "repeat" to "true", "days" to "0")))
        assertTrue(formIsValid(lines, mapOf("name" to "Shop", "repeat" to "true", "days" to "30")))
    }

    @Test fun checksTheFieldsOfTheInventory() {
        val fields = listOf("url", "number", "money", "text").map { Record(it, JSONObject().put("type", it)) }
        fun valid(values: String) = customValid(fields, JSONObject(values))
        assertTrue(valid("{}"))
        assertTrue(valid("""{"url":null,"number":"1,5","text":"anything","money":{"amount":"10","currency":"CZK"}}"""))
        assertFalse(valid("""{"url":"not an address"}"""))
        assertFalse(valid("""{"number":"many"}"""))
        assertFalse(valid("""{"money":{"amount":"10","currency":""}}"""))
        assertFalse(valid("""{"money":"10"}"""))
    }

    @Test fun aRenamedOptionKeepsItsIdentity() {
        val before = listOf("1" to "New", "2" to "Used", "3" to "Broken")
        assertEquals(listOf("1" to "New", "2" to "Second-hand", "3" to "Broken"), keepOptions(before, listOf("New", "Second-hand", "Broken")))
        assertEquals(listOf("3" to "Broken", "1" to "New", "2" to "Used"), keepOptions(before, listOf("Broken", "New", "Used")))
        assertEquals(listOf("1" to "New", "2" to "Used", "3" to "Broken", null to "Lost"), keepOptions(before, listOf("New", "Used", "Broken", "Lost")))
        assertEquals("a removed line gives its identity to nobody", listOf("1" to "New", null to "Sold"), keepOptions(before, listOf("New", "Sold")))
    }

    @Test fun findsTheTokenOfAnInvitation() {
        val token = "ewzB8W70oOVLkMI-TCAT8w"
        val server = Endpoint.parse("https://home.example/inventory")
        assertEquals(token, server.invitation(" $token "))
        assertEquals(token, server.invitation("https://home.example/inventory/invite/$token"))
        assertNull(server.invitation("https://other.example/inventory/invite/$token"))
        assertNull(server.invitation("https://home.example/inventory/items/$token"))
        assertNull(server.invitation("hello"))
    }

    @Test fun aMomentIsShownAsTheDayOfTheOwner() {
        val prague = java.time.ZoneId.of("Europe/Prague")
        fun day(value: String) = dayOf(value, prague).toString()
        assertEquals("2026-12-22", day("2026-12-22"))
        assertEquals("2026-12-23", day("2026-12-22T23:30:00.157106Z"))
        assertEquals("2026-12-22", day("2026-12-22T22:30:00Z"))
        assertEquals("a date without a time is not moved", "2026-12-22",
            dayOf("2026-12-22T00:00:00Z", java.time.ZoneId.of("America/New_York")).toString())
    }
}
