package uk.vojt.denis.inventario

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class OrganizeTest {
    @Test fun changingAndMovingAChoiceKeepsItsId() {
        val edited = editedChoices(listOf("b" to "Green", "a" to " Crimson "), " Blue\nGold")
        assertEquals(listOf("b" to "Green", "a" to "Crimson", null to "Blue", null to "Gold"), edited)
        assertTrue(validChoices(edited))
    }

    @Test fun removingAndRetypingAChoiceStartsANewIdentity() {
        val edited = editedChoices(listOf("b" to "Green"), "\nRed\n")
        assertEquals(listOf("b" to "Green", null to "Red"), edited)
        assertFalse(validChoices(editedChoices(listOf("a" to "  "), "Red")))
        assertFalse(validChoices(editedChoices(listOf("a" to "Červená"), " Červená ")))
        assertFalse(validChoices(editedChoices(listOf("a" to "á"), "a\u0301")))
    }

    @Test fun creatingEitherKindOfTagSendsItsCanonicalSlug() {
        for (kind in listOf("file", "commodity")) {
            val label = "Žluťoučký Жёлтый 123"
            val fields = tagAttributes(label, "blue", kind)
            assertEquals(kind, fields.getString("kind"))
            assertEquals(label, fields.getString("label"))
            assertEquals("žluťoučký-жёлтый-123", fields.getString("slug"))
        }
        fun slug(label: String) = tagAttributes(label, "muted", "file").getString("slug")
        assertEquals("kuchyně-usb-書類", slug("  Kuchyne\u030c / USB---📦 書類! "))
        assertEquals("नमस्ते-ος", slug("\u0301नमस्ते / \u0301ΟΣ"))
        assertEquals("", slug("📦"))
    }

    @Test fun changingTheLabelKeepsTheSlugAndKind() {
        val fields = tagAttributes("New", "green", null)
        assertEquals("New", fields.getString("label"))
        assertEquals("green", fields.getString("color"))
        assertFalse(fields.has("slug"))
        assertFalse(fields.has("kind"))
    }

    @Test fun renamingATypeDoesNotSetAnIcon() {
        val type = Record("1", obj("icon" to ""))
        val renamed = typeAttributes(type, "Other", "Parts", "")
        assertEquals("Parts", renamed.getString("name"))
        assertFalse(renamed.has("icon"))
        val changed = typeAttributes(type, "Other", "Other", "car")
        assertEquals("car", changed.getString("icon"))
        assertFalse(changed.has("name"))
        assertEquals("package", typeAttributes(null, "", "Parts", "package").getString("icon"))
    }

    @Test fun blankDefaultsStayDistinctFromMissingAndClearedValues() {
        val line = FormLine("default", 0, Input.Notes, keepSpaces = true)
        assertEquals("   ", textDefault(line.submitted("   "), "   "))
        assertEquals("  red  ", textDefault(line.submitted("  red  "), null))
        assertEquals("", textDefault("", ""))
        assertNull(textDefault("", "Clear me"))
        assertNull(textDefault("", JSONObject.NULL))
        assertEquals("Name", FormLine("name", 0).submitted(" Name "))
        assertEquals(" ABC ", FormLine("password", 0, Input.Password).submitted(" ABC "))
    }
}
