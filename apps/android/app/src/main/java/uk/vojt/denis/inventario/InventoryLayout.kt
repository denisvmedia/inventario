package uk.vojt.denis.inventario

import android.content.Context
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.edit

internal class InventoryLayout(
    val list: LazyListState, val grid: LazyListState, private val columns: MutableIntState,
    showGrid: Boolean, private val save: (Boolean) -> Unit,
) {
    private var gridAnchor: Int? = null

    var showGrid by mutableStateOf(showGrid)
        private set

    fun toggle() {
        if (showGrid) list.requestScrollToItem(grid.firstVisibleItemIndex * columns.intValue)
        else gridAnchor = list.firstVisibleItemIndex
        showGrid = !showGrid
        save(showGrid)
    }

    fun resizeGrid(nextColumns: Int) {
        val savedAnchor = gridAnchor
        if (savedAnchor == null && columns.intValue == nextColumns) return
        val firstItem = savedAnchor ?: grid.firstVisibleItemIndex * columns.intValue
        columns.intValue = nextColumns
        gridAnchor = null
        grid.requestScrollToItem(firstItem / nextColumns)
    }

    fun resetScroll() {
        gridAnchor = null
        list.requestScrollToItem(0)
        grid.requestScrollToItem(0)
    }
}

@Composable
internal fun rememberInventoryLayout(): InventoryLayout {
    val context = LocalContext.current.applicationContext
    val list = rememberLazyListState()
    val grid = rememberLazyListState()
    val gridColumns = rememberSaveable { mutableIntStateOf(1) }
    return remember(context, list, grid, gridColumns) {
        val settings = context.getSharedPreferences("inventory-display", Context.MODE_PRIVATE)
        InventoryLayout(list, grid, gridColumns, settings.getBoolean("grid", false)) { enabled ->
            settings.edit { putBoolean("grid", enabled) }
        }
    }
}
