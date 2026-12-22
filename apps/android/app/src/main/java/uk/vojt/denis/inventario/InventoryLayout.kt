package uk.vojt.denis.inventario

import android.content.Context
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.edit

internal class InventoryLayout(
    val list: LazyListState, val grid: LazyGridState, showGrid: Boolean, private val save: (Boolean) -> Unit,
) {
    var showGrid by mutableStateOf(showGrid)
        private set

    /** Both layouts have the filter row at index 0, so an index means the same item in either. */
    fun toggle() {
        if (showGrid) list.requestScrollToItem(grid.firstVisibleItemIndex)
        else grid.requestScrollToItem(list.firstVisibleItemIndex)
        showGrid = !showGrid
        save(showGrid)
    }

    fun resetScroll() {
        list.requestScrollToItem(0)
        grid.requestScrollToItem(0)
    }
}

@Composable
internal fun rememberInventoryLayout(): InventoryLayout {
    val context = LocalContext.current.applicationContext
    val list = rememberLazyListState()
    val grid = rememberLazyGridState()
    return remember(context, list, grid) {
        val settings = context.getSharedPreferences("inventory-display", Context.MODE_PRIVATE)
        InventoryLayout(list, grid, settings.getBoolean("grid", false)) { enabled ->
            settings.edit { putBoolean("grid", enabled) }
        }
    }
}
