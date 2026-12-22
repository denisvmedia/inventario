package uk.vojt.denis.inventario

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class WireModelsTest {
    @Test fun anEmptyListCanArriveAsNull() {
        assertEquals(0, JSONObject("""{"data":null}""").rows().size)
        assertEquals(0, JSONObject("""{"data":[]}""").rows().size)
        assertThrows(org.json.JSONException::class.java) { JSONObject("""{"error":"no"}""").rows() }
    }

    @Test fun anInventoryIsReadBackAsItWasStored() {
        val group = Group("7", "home", "Home \"main\"", "CZK", "viewer", "Flat", listOf("loans", "files"), migrating = true, icon = "🏡")
        assertEquals(group, Wire.group(JSONObject(Wire.stored(group))))
        assertEquals(group.copy(hidden = emptyList(), migrating = false),
            Wire.group(JSONObject(Wire.stored(group.copy(hidden = emptyList(), migrating = false)))))
    }

    @Test fun readsOneOrSeveralRecognizedProducts() {
        fun products(attributes: String) = Wire.scannedProducts(JSONObject("""{"data":{"attributes":$attributes}}"""))
        val one = products("""{"fields":{"name":{"value":"Lamp","confidence":0.9},"brand":{"value":null},"count":{"value":2}}}""").single()
        assertEquals("Lamp", one.name)
        assertEquals(setOf("name", "count"), one.values.keys().asSequence().toSet())
        assertEquals(listOf("Lamp", "Chair"), products("""{"fields":{"name":{"value":"Lamp"}},"items":[
            {"fields":{"name":{"value":"Lamp"}}},{"fields":{"name":{"value":"Chair"}}},{"fields":{}}]}""").map(ScannedProduct::name))
        assertEquals("a photo with nothing on it", 0, products("""{"fields":{}}""").size)
    }

    @Test fun aBlankPriceClearsTheStoredOne() {
        fun write(purchase: PurchaseFields, count: Int = 1) = ItemFields("Lamp", "", "", "", "", null, count = count, purchase = purchase)
            .applyTo(JSONObject("""{"original_price":"10","converted_original_price":"250","short_name":"Lamp"}"""))
        val cleared = write(PurchaseFields("", "", "", "", ""))
        assertTrue(cleared.has("original_price") && cleared.isNull("original_price"))
        assertTrue(cleared.isNull("converted_original_price"))
        val kept = write(PurchaseFields("10", "EUR", "250", "2026-01-31", "2028-01-31", keepConversion = true))
        assertEquals("250", kept.getString("converted_original_price"))
        assertEquals("2028-01-31", kept.getString("warranty_expires_at"))
        assertTrue("several pieces have no warranty of their own",
            write(PurchaseFields("10", "EUR", "250", "", "2028-01-31"), count = 3).isNull("warranty_expires_at"))
    }

    @Test fun anItemIsWorthItsCurrentValueElseWhatItCost() {
        fun item(prices: String) = Wire.item(JSONObject("""{"id":"i","attributes":{"name":"Chair",$prices}}"""))
        assertEquals("5749.77", item(""""original_price":"249.99","original_price_currency":"USD","converted_original_price":"5749.77"""").worth("CZK")?.toPlainString())
        assertEquals("300", item(""""original_price":"4500","original_price_currency":"CZK","current_price":"300"""").worth("CZK")?.toPlainString())
        assertEquals("a converted price does not apply to the currency of the inventory", null,
            item(""""original_price":null,"original_price_currency":"CZK","converted_original_price":"0"""").worth("CZK"))
        assertEquals("a free item has a price", 0, item(""""original_price":"0","original_price_currency":"CZK"""").worth("CZK")?.signum())
    }

    @Test fun aTypeStartsEmptyFieldsWithItsValue() {
        fun field(id: String, value: String) = Record(id, JSONObject("""{"templates":[{"item_type_id":"t1","default_value":$value}]}"""))
        val fields = listOf(field("color", "\"red\""), field("price", """{"amount":"5","currency":"CZK"}"""), field("size", "null"), field("used", "false"))
        val filled = withDefaults(fields, "t1", JSONObject("""{"color":"blue","used":null}"""))
        assertEquals("a value that is there stays", "blue", filled.text("color"))
        assertEquals("5", filled.getJSONObject("price").text("amount"))
        assertFalse(filled.has("size"))
        assertEquals("false", filled.text("used"))
        assertEquals(1, withDefaults(fields, "another", JSONObject("""{"color":"blue"}""")).length())
    }

    @Test fun shortNamesAreCutBetweenCharacters() {
        assertEquals("🚲🚲", "🚲🚲🚲".takeRunes(2))
        assertEquals("bike", "bike".takeRunes(40))
    }

    @Test fun readsWebAddressesInBothForms() {
        val expected = listOf("https://a.example", "https://b.example")
        assertEquals(expected, Wire.webAddresses(JSONObject("""{"urls":["https://a.example","https://b.example"]}""")))
        assertEquals(expected, Wire.webAddresses(JSONObject("""{"urls":"https://a.example\nhttps://b.example\n"}""")))
        assertEquals(emptyList<String>(), Wire.webAddresses(JSONObject()))
    }

    @Test fun tellsABackupFromOtherFiles() {
        fun file(kind: String) = Wire.file(JSONObject("""{"id":"f","attributes":{"path":"x.xml","mime_type":"application/xml",
            "links":[{"id":"l","entity_type":"$kind","entity_id":"e"}]}}"""))
        assertTrue(file("export").isBackup)
        assertFalse(file("commodity").isBackup)
        assertEquals("x.xml", file("export").title)
    }
}
