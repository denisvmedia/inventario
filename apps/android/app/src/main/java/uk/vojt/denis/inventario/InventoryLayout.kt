package uk.vojt.denis.inventario

import android.content.Context
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.edit

/** Rows for a narrow list, cards with more details where there is room, and photo tiles for either. */
internal enum class ItemsView { Rows, Cards, Tiles }

/** Whether a kind of list shows picture tiles or rows. Every list of that kind follows it, and the phone remembers it. */
internal class ListShape(context: Context, private val key: String, usual: Boolean) {
    private val settings = context.getSharedPreferences("inventory-display", Context.MODE_PRIVATE)
    var tiles by mutableStateOf(settings.getBoolean(key, usual))
        private set

    fun choose(asTiles: Boolean) {
        tiles = asTiles
        settings.edit { putBoolean(key, asTiles) }
    }
}

@Composable
internal fun rememberListShape(key: String, usual: Boolean = false): ListShape {
    val context = LocalContext.current.applicationContext
    return remember(context, key) { ListShape(context, key, usual) }
}

internal class InventoryLayout(
    val list: LazyListState, val cards: LazyGridState, val tiles: LazyGridState, val shape: ListShape,
) {
    private var settled by mutableStateOf<ItemsView?>(null)
    private var settledWide = false
    private var settledItem: String? = null
    private var left: Position? = null

    fun view(wide: Boolean): ItemsView = if (shape.tiles) ItemsView.Tiles else if (wide) ItemsView.Cards else ItemsView.Rows

    fun first(view: ItemsView): Int = if (view == ItemsView.Rows) list.firstVisibleItemIndex else grid(view).firstVisibleItemIndex

    fun atStart(view: ItemsView): Boolean = !(if (view == ItemsView.Rows) list.canScrollBackward else grid(view).canScrollBackward)

    fun last(view: ItemsView): Int = (if (view == ItemsView.Rows) list.layoutInfo.visibleItemsInfo.lastOrNull()?.index
    else grid(view).layoutInfo.visibleItemsInfo.lastOrNull()?.index) ?: 0

    fun grid(view: ItemsView): LazyGridState = if (view == ItemsView.Tiles) tiles else cards

    fun resetScroll() {
        list.requestScrollToItem(0)
        cards.requestScrollToItem(0)
        tiles.requestScrollToItem(0)
    }

    suspend fun scrollToTop() {
        val view = settled ?: return
        if (view == ItemsView.Rows) list.animateScrollToItem(0) else grid(view).animateScrollToItem(0)
    }

    /**
     * Keeps the place in the list when its shape changes. An opened item stays at its height on the screen, and the
     * wide list comes back to where it was. Without an item the first one stays first. Every view has the filters at
     * index 0, so an index means the same item in all of them.
     */
    fun settle(view: ItemsView, wide: Boolean, item: String?) {
        val old = settled
        if (old != null && (old != view || settledWide != wide)) {
            val id = item ?: settledItem
            val before = left?.takeIf { wide && !settledWide && it.view == view && id != null && id in it.items }
            if (settledWide && !wide) left = position(old)
            if (before != null) request(view, before.index, before.offset)
            else {
                val place = id?.let { place(old, it) }
                request(view, place?.first ?: first(old), -(place?.second ?: 0).coerceIn(0, height(old) / 2))
            }
        }
        settled = view
        settledWide = wide
        settledItem = item
    }

    private class Position(val view: ItemsView, val index: Int, val offset: Int, val items: List<Any>)

    private fun position(view: ItemsView): Position =
        if (view == ItemsView.Rows) Position(view, list.firstVisibleItemIndex, list.firstVisibleItemScrollOffset,
            list.layoutInfo.visibleItemsInfo.map { it.key })
        else grid(view).let { grid ->
            Position(view, grid.firstVisibleItemIndex, grid.firstVisibleItemScrollOffset, grid.layoutInfo.visibleItemsInfo.map { it.key })
        }

    private fun request(view: ItemsView, index: Int, offset: Int) =
        if (view == ItemsView.Rows) list.requestScrollToItem(index, offset) else grid(view).requestScrollToItem(index, offset)

    private fun height(view: ItemsView): Int =
        (if (view == ItemsView.Rows) list.layoutInfo.viewportSize else grid(view).layoutInfo.viewportSize).height

    /** The index of a visible item and its distance from the top. */
    private fun place(view: ItemsView, id: String): Pair<Int, Int>? =
        if (view == ItemsView.Rows) list.layoutInfo.visibleItemsInfo.firstOrNull { it.key == id }?.let { it.index to it.offset }
        else grid(view).layoutInfo.visibleItemsInfo.firstOrNull { it.key == id }?.let { it.index to it.offset.y }
}

@Composable
internal fun rememberInventoryLayout(shape: ListShape): InventoryLayout {
    val list = rememberLazyListState()
    val cards = rememberLazyGridState()
    val tiles = rememberLazyGridState()
    return remember(shape, list, cards, tiles) { InventoryLayout(list, cards, tiles, shape) }
}
