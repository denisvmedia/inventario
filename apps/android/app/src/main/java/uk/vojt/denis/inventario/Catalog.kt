package uk.vojt.denis.inventario

import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.listSaver

internal data class CatalogQuery(
    val search: String = "", val area: String = "", val unassigned: Boolean = false, val type: String = "",
    val status: String = "", val sort: String = "", val warranty: String = "", val lent: Boolean = false,
) {
    val filters get() = listOf(area.isNotEmpty() || unassigned, type.isNotEmpty(), status.isNotEmpty(),
        warranty.isNotEmpty(), lent).count { it }

    fun withoutFilters() = CatalogQuery(search = search, sort = sort)

    companion object {
        val Saver = listSaver<CatalogQuery, Any>(
            save = { listOf(it.search, it.area, it.unassigned, it.type, it.status, it.sort, it.warranty, it.lent) },
            restore = {
                CatalogQuery(it[0] as String, it[1] as String, it[2] as Boolean, it[3] as String, it[4] as String,
                    it[5] as String, it[6] as String, it[7] as Boolean)
            },
        )
    }
}

/** Items loaded for the current query. It outlives the list screen, so going back shows the list as it was. */
internal class Catalog(private val api: InventoryApi, private val group: String) {
    var rows by mutableStateOf<List<Item>?>(null)
        private set
    var total by mutableStateOf<Int?>(null)
        private set
    var hasMore by mutableStateOf(false)
        private set
    var loading by mutableStateOf(false)
        private set
    var failure by mutableStateOf<Failure?>(null)
        private set
    var nextFailure by mutableStateOf<Failure?>(null)
        private set
    var activity by mutableStateOf<Map<String, ItemActivity>>(emptyMap())
        private set
    /** Pages opened in this session, by item ID. */
    val opened = mutableMapOf<String, Pair<Item, ItemExtras>>()
    private var query: CatalogQuery? = null
    private var pages = 1
    private var turns = 0

    val shownSearch get() = query?.search.orEmpty()

    fun find(id: String): Item? = rows?.firstOrNull { it.id == id }

    private suspend fun page(query: CatalogQuery, number: Int) = api.items(
        group, query.search, query.area, query.unassigned, number, query.type, query.status, query.sort,
        warrantyStatus = query.warranty, onlyLent = query.lent,
    )

    /** Loads the query from the start. The previous rows stay visible until the new ones arrive. */
    suspend fun load(next: CatalogQuery) {
        val count = if (query == next) pages else 1
        val turn = ++turns
        loading = true
        failure = null
        nextFailure = null
        try {
            attempt({ failure = it }) {
                val fresh = mutableListOf<Item>()
                var number = 1
                do {
                    val result = page(next, number)
                    fresh += result.entries
                    hasMore = result.hasMore
                    total = result.total
                } while (result.hasMore && number++ < count)
                pages = minOf(number, count)
                query = next
                rows = fresh.distinctBy(Item::id)
            }
        } finally {
            // A canceled load ends after the one that replaced it has started.
            if (turn == turns) loading = false
        }
        loadActivity(rows.orEmpty(), replace = true)
    }

    suspend fun more() {
        val current = query ?: return
        if (loading || !hasMore) return
        nextFailure = null
        attempt({ nextFailure = it }) {
            val result = page(current, pages + 1)
            if (query != current) return@attempt
            pages++
            rows = (rows.orEmpty() + result.entries).distinctBy(Item::id)
            hasMore = result.hasMore
            total = result.total
            loadActivity(result.entries, replace = false)
        }
    }

    // Loan and service marks are an addition to the list; without them it is still complete.
    private suspend fun loadActivity(items: List<Item>, replace: Boolean) = attempt({}) {
        val found = items.map(Item::id).chunked(30).map { api.itemActivity(group, it) }
            .fold(emptyMap<String, ItemActivity>()) { all, part -> all + part }
        activity = if (replace) found else activity + found
    }
}
