package uk.vojt.denis.inventario

import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.Saver
import java.net.URLDecoder
import java.net.URLEncoder

/**
 * What the item list shows. It is written and read as the query of the items endpoint, so a saved view keeps
 * conditions this screen has no control for.
 */
internal data class CatalogQuery(
    val search: String = "", val area: String = "", val unassigned: Boolean = false, val type: String = "",
    val status: String = "", val sort: String = "", val warranty: String = "", val lent: Boolean = false,
    val place: String = "", val seller: String = "", val tags: List<String> = emptyList(), val missing: Set<String> = emptySet(),
    val active: Boolean = false, val other: List<Pair<String, String>> = emptyList(),
) {
    val filters get() = listOf(area.isNotEmpty() || unassigned || place.isNotEmpty(), type.isNotEmpty(), status.isNotEmpty(),
        warranty.isNotEmpty(), lent, seller.isNotEmpty(), tags.isNotEmpty(), active).count { it } + missing.size + other.size

    fun withoutFilters() = CatalogQuery(search = search, sort = sort)

    fun parameters(): List<Pair<String, String>> = buildList {
        fun put(key: String, value: String) { if (value.isNotBlank()) add(key to value) }
        put("q", search.trim())
        put("area_id", area)
        put("location_id", place)
        if (unassigned) add("unassigned" to "true")
        put("type", type)
        put("status", status)
        put("warranty_status", warranty)
        put("seller_id", seller)
        put("tags", tags.joinToString(","))
        if (lent) add("lent_out" to "true")
        if (active) add("include_inactive" to "false")
        missing.sorted().forEach { add(it to "true") }
        addAll(other)
        put("sort", sort)
    }

    fun text(): String = parameters().joinToString("&") { (key, value) ->
        "${URLEncoder.encode(key, "UTF-8")}=${URLEncoder.encode(value, "UTF-8")}"
    }

    companion object {
        val gaps = listOf("no_photo", "no_purchase_price", "no_purchase_date", "no_tags")
        private val single = setOf("q", "area_id", "location_id", "type", "status", "warranty_status", "seller_id", "tags", "sort")
        val Saver = Saver<CatalogQuery, String>({ it.text() }, ::parse)

        fun parse(text: String): CatalogQuery {
            val pairs = text.trim().removePrefix("?").split('&').filter(String::isNotEmpty).map { part ->
                val (key, value) = part.split('=', limit = 2).let { it[0] to it.getOrElse(1) { "" } }
                URLDecoder.decode(key, "UTF-8") to URLDecoder.decode(value, "UTF-8")
            }.filter { it.first !in setOf("page", "per_page") && it.second.isNotBlank() }
            // A condition with several values has no control here, so all of it is kept as it is.
            val several = pairs.groupBy { it.first }.filterValues { it.size > 1 }.keys
            fun one(key: String) = if (key in several) "" else pairs.firstOrNull { it.first == key }?.second.orEmpty()
            fun yes(key: String) = one(key) == "true"
            val known = pairs.filter { (key, value) ->
                key !in several && (key in single || key in gaps && value == "true" ||
                    key in setOf("unassigned", "lent_out") && value == "true" || key == "include_inactive" && value == "false")
            }
            return CatalogQuery(
                one("q"), one("area_id"), yes("unassigned"), one("type"), one("status"), one("sort"), one("warranty_status"),
                yes("lent_out"), one("location_id"), one("seller_id"), one("tags").split(',').filter(String::isNotBlank),
                gaps.filter(::yes).toSet(), one("include_inactive") == "false", pairs - known.toSet(),
            )
        }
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

    private suspend fun page(query: CatalogQuery, number: Int) = api.itemPage(group, query.parameters(), number)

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
