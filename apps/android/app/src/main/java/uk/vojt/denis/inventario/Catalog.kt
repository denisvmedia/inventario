package uk.vojt.denis.inventario

import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.Saver
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewmodel.compose.SavedStateHandleSaveableApi
import androidx.lifecycle.viewmodel.compose.saveable
import kotlinx.coroutines.delay
import java.net.URLDecoder
import java.net.URLEncoder

/**
 * What the item list shows. It is written and read as the query of the items endpoint, so a saved view keeps
 * conditions this screen has no control for. A list shows the items in use unless it asks for a status, for the
 * archive (everything that is sold, lost or gone in another way), or for all of them with [active] off.
 */
internal data class CatalogQuery(
    val search: String = "", val area: String = "", val unassigned: Boolean = false, val type: String = "",
    val status: String = "", val sort: String = "", val warranty: String = "", val lent: Boolean = false,
    val place: String = "", val seller: String = "", val tags: List<String> = emptyList(), val missing: Set<String> = emptySet(),
    val active: Boolean = true, val archived: Boolean = false, val other: List<Pair<String, String>> = emptyList(),
) {
    val filters get() = listOf(area.isNotEmpty() || unassigned || place.isNotEmpty(), type.isNotEmpty(), status.isNotEmpty(),
        warranty.isNotEmpty(), lent, seller.isNotEmpty(), tags.isNotEmpty(), !active, archived).count { it } + missing.size + other.size

    /** Whether something narrows the list that was opened for [start]. */
    fun narrows(start: CatalogQuery) = copy(search = "", sort = "") != start.copy(search = "", sort = "")

    fun withoutFilters(start: CatalogQuery = CatalogQuery()) = start.copy(search = search, sort = sort)

    /**
     * The same query, still limited to what the list was opened for. A filter that is set takes the place of what a saved view asks for in
     * [other] under the same name. The server would show the items of both.
     */
    fun within(start: CatalogQuery): CatalogQuery {
        val limited = limited(start)
        val set = limited.controls().map { it.first }.toSet()
        return limited.copy(other = limited.other.filter { it.first !in set })
    }

    private fun limited(start: CatalogQuery) = if (start == CatalogQuery()) this else copy(
        area = start.area.ifEmpty { area }, place = start.place.ifEmpty { place }, type = start.type.ifEmpty { type },
        seller = start.seller.ifEmpty { seller }, tags = (start.tags + tags).distinct(),
        unassigned = unassigned && start.area.isEmpty() && start.place.isEmpty(), archived = start.archived || archived,
        // The tag of the list is a condition of its own, never one of several to choose from.
        other = if (start.tags.isEmpty()) other else other - anyTag,
    )

    /**
     * Whether [within] keeps all of this. A list of one place, type or seller cannot show another one, a list of one tag can ask
     * neither for any of several others nor for items without it, and an archive has no items in use.
     */
    fun fits(start: CatalogQuery) =
        listOf(Triple("area_id", start.area, area), Triple("location_id", start.place, place), Triple("type", start.type, type),
            Triple("seller_id", start.seller, seller)).all { (key, own, asked) -> own.isEmpty() || (more(key) + asked).all { it.isEmpty() || it == own } } &&
            (!unassigned || start.area.isEmpty() && start.place.isEmpty()) &&
            (start.tags.isEmpty() || (tags.size < 2 || anyTag !in other) && NO_TAGS !in missing && start.tags.none(excluded::contains)) &&
            (!start.archived || (statuses + status).all { it.isEmpty() || it in gone })

    /** Items with the tags [chosen]. Such an item is not without tags, and none of its tags is left out. */
    fun tagged(chosen: List<String>) = if (chosen.isEmpty()) copy(tags = chosen) else copy(tags = chosen, missing = missing - NO_TAGS,
        other = other.filter { it.first != EXCLUDED } + (excluded - chosen.toSet()).map { EXCLUDED to it })

    /** Items that lack everything in [gaps]. An item without tags has none to look for or to leave out. */
    fun lacking(gaps: Set<String>) = if (NO_TAGS !in gaps) copy(missing = gaps)
        else copy(missing = gaps, tags = emptyList(), other = other.filter { it.first != EXCLUDED && it.first != "tag_mode" })

    private fun more(key: String) = other.filter { it.first == key }.map { it.second }
    private val statuses get() = more("status")
    private val excluded get() = more(EXCLUDED).flatMap { it.split(',') }.map(String::trim).filter(String::isNotEmpty)

    /** The archive of what this query looks through, or null when the query says itself which statuses it wants. */
    val archive get() = if (status.isNotEmpty() || archived || !active || statuses.isNotEmpty()) null else copy(archived = true)

    /** Whether it asks for one place, area, type, seller or tag, or for the archive of one or of everything, and nothing else. */
    val isSubject get() = listOf(area, place, type, seller, tags.singleOrNull().orEmpty()).count(String::isNotEmpty).let { it == 1 || it == 0 && archived } &&
        !narrows(CatalogQuery(area = area, place = place, type = type, seller = seller, tags = tags.take(1), archived = archived))

    /** The kind and the id of the location or area whose page shows exactly this, or null. */
    val spot get() = when {
        area.isNotEmpty() && this == CatalogQuery(area = area) -> "area" to area
        place.isNotEmpty() && this == CatalogQuery(place = place) -> "location" to place
        else -> null
    }

    fun parameters(): List<Pair<String, String>> {
        val (order, conditions) = controls().partition { it.first == "sort" }
        return conditions + other + order
    }

    /** The conditions that this screen has a control for. */
    private fun controls(): List<Pair<String, String>> = buildList {
        fun put(key: String, value: String) { if (value.isNotBlank()) add(key to value) }
        put("q", search.trim())
        put("area_id", area)
        put("location_id", place)
        if (unassigned) add("unassigned" to "true")
        put("type", type)
        if (status.isEmpty() && statuses.isEmpty() && archived) gone.forEach { add("status" to it) } else put("status", status)
        put("warranty_status", warranty)
        put("seller_id", seller)
        put("tags", tags.joinToString(","))
        if (lent) add("lent_out" to "true")
        if (active) add("include_inactive" to "false")
        missing.sorted().forEach { add(it to "true") }
        put("sort", sort)
    }

    fun text(): String = parameters().joinToString("&") { (key, value) ->
        "${URLEncoder.encode(key, "UTF-8")}=${URLEncoder.encode(value, "UTF-8")}"
    }

    companion object {
        private val gone = ItemStatus.entries.filter { it != ItemStatus.InUse }.map(ItemStatus::code)
        private val anyTag = "tag_mode" to "any"
        const val NO_TAGS = "no_tags"
        private const val EXCLUDED = "tags_exclude"
        val gaps = listOf("no_photo", "no_purchase_price", "no_purchase_date", NO_TAGS)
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
            val archived = pairs.filter { it.first == "status" }.map { it.second }.let { it.size == gone.size && it.toSet() == gone.toSet() }
            val known = pairs.filter { (key, value) ->
                key == "status" && archived || key !in several && (key in single || key in gaps && value == "true" ||
                    key in setOf("unassigned", "lent_out") && value == "true" || key == "include_inactive" && value == "false")
            }
            return CatalogQuery(
                one("q"), one("area_id"), yes("unassigned"), one("type"), one("status"), one("sort"), one("warranty_status"),
                yes("lent_out"), one("location_id"), one("seller_id"), one("tags").split(',').filter(String::isNotBlank),
                gaps.filter(::yes).toSet(), one("include_inactive") == "false", archived, pairs - known.toSet(),
            )
        }
    }
}

/**
 * One list of items: what it looks for, what came back, and what is picked in it. [start] is what the list was opened for. It is
 * the subject of the screen, so it is no filter that the user can take away.
 */
internal class ItemList(
    val catalog: Catalog, query: MutableState<CatalogQuery>, picked: MutableState<Set<String>> = mutableStateOf(emptySet()),
    val start: CatalogQuery = CatalogQuery(),
) {
    var query by query
        private set
    var picked by picked
    /** Whether taps pick items, also before the first one is picked. */
    var choosing by mutableStateOf(false)
    private var read: Pair<CatalogQuery, Int>? = null

    fun search(next: CatalogQuery, layout: InventoryLayout) {
        val limited = next.within(start)
        if (limited == query) return
        layout.resetScroll()
        // An action on several items never includes one that is out of sight.
        picked = emptySet()
        choosing = false
        query = limited
    }

    /** Loads the list, unless it is here already: a page that was covered by another one comes back as it was. */
    suspend fun load(reload: Int) {
        val wanted = query to reload
        if (wanted == read && catalog.failure == null) return
        if (query.search != catalog.shownSearch) delay(250)
        // A load that is canceled halfway can already have changed the rows.
        read = null
        catalog.load(query)
        read = wanted
    }
}

/** Keeps a list that was opened from another page while an item lies over it, and its filters also when Android ends the app meanwhile. */
@OptIn(SavedStateHandleSaveableApi::class)
internal class OpenedList(private val saved: SavedStateHandle) : ViewModel() {
    private var list: ItemList? = null
    private var owner: InventoryApi? = null
    private var query: MutableState<CatalogQuery>? = null
    private val picked = saved.saveable("picked", stateSaver = SetSaver) { mutableStateOf(emptySet<String>()) }

    fun of(api: InventoryApi, group: String, wanted: CatalogQuery): ItemList {
        val known = list
        if (known != null && owner === api) return known
        owner = api
        if (known != null) picked.value = emptySet()
        // Several conditions at once, as in a saved view, stay filters.
        val start = if (wanted.isSubject) wanted.copy(search = "", sort = "") else CatalogQuery()
        val current = query ?: saved.saveable("query", stateSaver = CatalogQuery.Saver) { mutableStateOf(wanted) }.also { query = it }
        current.value = current.value.within(start)
        return ItemList(Catalog(api, group), current, picked, start).also { list = it }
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
    /** How many items the same query finds in the archive. */
    var archived by mutableIntStateOf(0)
        private set
    /** Pages opened in this session, by item ID. */
    val opened = mutableMapOf<String, Pair<Item, ItemExtras>>()
    private var query: CatalogQuery? = null
    private var pages = 1
    private var turns = 0

    val shownSearch get() = query?.search.orEmpty()

    /** The item as a list last showed it, until its page has loaded. */
    fun find(id: String): Item? = rows?.firstOrNull { it.id == id } ?: met?.takeIf { it.id == id }
    fun meet(item: Item?) { met = item }
    private var met: Item? = null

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
        countArchive()
        loadActivity(rows.orEmpty())
    }

    // The count is an addition to the list as well. A failed one leaves the archive in the menu of the list.
    private suspend fun countArchive() {
        val current = query ?: return
        val archive = current.archive
        var found = 0
        if (archive != null) attempt({}) { found = api.itemPage(group, archive.parameters(), 1, size = 1).total ?: 0 }
        if (query == current) archived = found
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
            loadActivity(result.entries)
        }
    }

    // Loan and service marks are an addition to the list; without them it is still complete. Another page can load meanwhile, so the marks
    // of all items in the list stay.
    private suspend fun loadActivity(items: List<Item>) = attempt({}) {
        val found = items.map(Item::id).chunked(LIST_PAGE).map { api.itemActivity(group, it) }
            .fold(emptyMap<String, ItemActivity>()) { all, part -> all + part }
        val listed = rows.orEmpty().mapTo(mutableSetOf(), Item::id)
        activity = (activity + found).filterKeys { it in listed }
    }
}
