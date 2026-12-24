package uk.vojt.denis.inventario

import android.annotation.SuppressLint
import androidx.lifecycle.SavedStateHandle
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/** What is left of a list when Android ends the app in the background and the person comes back to it. */
@RunWith(AndroidJUnit4::class)
class OpenedListTest {
    private val api = InventoryApi(Connection(Endpoint.parse("https://inventory.example.org", false), null))
    private val area = CatalogQuery(area = "a1")

    @SuppressLint("RestrictedApi")
    private fun afterTheEnd(change: (ItemList) -> Unit): ItemList {
        lateinit var list: ItemList
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val saved = SavedStateHandle()
            change(OpenedList(saved).of(api, "home", area))
            list = OpenedList(SavedStateHandle.createHandle(saved.savedStateProvider().saveState(), null)).of(api, "home", area)
        }
        return list
    }

    @Test fun nothingPickedStaysNothingPicked() {
        val list = afterTheEnd {}
        assertEquals(area, list.query)
        assertEquals(emptySet<String>(), list.picked)
    }

    @Test fun pickedItemsStayPicked() {
        assertEquals(setOf("i1", "i2"), afterTheEnd { it.picked = setOf("i1", "i2") }.picked)
    }
}
