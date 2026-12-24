package uk.vojt.denis.inventario

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class WireModelsTest {
    @Test fun anInventoryIsReadBackAsItWasStored() {
        val group = Group("7", "home", "Home \"main\"", "CZK", "viewer", "Flat", listOf("loans", "files"), migrating = true, icon = "🏡")
        assertEquals(group, Wire.group(JSONObject(Wire.stored(group))))
        assertEquals(group.copy(hidden = emptyList(), migrating = false),
            Wire.group(JSONObject(Wire.stored(group.copy(hidden = emptyList(), migrating = false)))))
    }
}
