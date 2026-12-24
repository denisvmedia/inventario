package uk.vojt.denis.inventario

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filter

@Composable
internal fun ItemsScreen(
    modifier: Modifier, group: Group, list: ItemList, areas: List<Area>, places: List<Place>, types: List<ItemType>, layout: InventoryLayout, photos: Photos,
    wide: Boolean, selected: String?, refresh: () -> Unit, open: (String) -> Unit,
    act: (ItemTask) -> Unit, movable: Boolean, lookups: ItemLookups, saveView: () -> Unit, manageViews: () -> Unit,
    add: () -> Unit, scanItem: () -> Unit, scanLabel: (() -> Unit)?, back: (() -> Unit)? = null, show: (CatalogQuery) -> Unit,
    page: PageHead? = null,
) {
    val catalog = list.catalog
    val query = list.query
    val start = list.start
    val picked = list.picked
    fun pick(items: Set<String>) { list.picked = items }
    fun change(next: CatalogQuery) = list.search(next, layout)
    val picking = picked.isNotEmpty() || list.choosing
    fun toggle(id: String) = pick(if (id in picked) picked - id else picked + id)
    fun tap(id: String) = if (picking) toggle(id) else open(id)
    fun stop() { list.choosing = false; pick(emptySet()) }
    var searching by rememberSaveable { mutableStateOf(false) }
    BackHandler(enabled = searching && !picking && query.search.isEmpty()) { searching = false }
    BackHandler(enabled = picking) { stop() }
    var filtering by rememberSaveable { mutableStateOf(false) }
    var pulled by remember { mutableStateOf(false) }
    LaunchedEffect(catalog.loading) { if (!catalog.loading) pulled = false }
    BackHandler(enabled = !picking && selected == null && (query.search.isNotEmpty() || query.narrows(start))) {
        change(if (query.search.isNotEmpty()) query.copy(search = "") else query.withoutFilters(start))
    }
    val rows = catalog.rows
    val noArea = stringResource(R.string.unassigned)
    // The page of an area or a location already says where its items are.
    fun location(item: Item): String? = if (start.area.isNotEmpty()) null else if (start.place.isNotEmpty()) areas.firstOrNull { it.id == item.areaId }?.name else
        areas.firstOrNull { it.id == item.areaId }?.let { areaName(it, places) } ?: if (item.areaId == null) noArea else null
    val view = layout.view(wide)
    val atTop by remember(view) { derivedStateOf { layout.first(view) == 0 } }
    SideEffect { layout.settle(view, wide, selected) }
    val narrowed = query.search.isNotEmpty() || query.narrows(start)
    // The row is in one of two places, and keeps how far it was moved to the side.
    val along = rememberLazyListState()
    val filterRow: @Composable (Dp) -> Unit = { margin ->
        FilterRow(query, start, ::change, areas, types, lookups, places, margin, along, openFilters = { filtering = true }, saveView, manageViews)
    }
    val archive = query.archive?.takeIf { catalog.archived > 0 && !picking && !catalog.loading && catalog.failure == null }

    // The page of a place starts with its name, and with the search field once someone opens it.
    val named = page != null && !searching && query.search.isEmpty()
    AppScreen(
        // The search field stays while the items pass under it.
        modifier = modifier, atTop = { layout.atStart(view) }, shown = query, back = if (picking) ::stop else back, close = picking,
        hidesOnScroll = named && !picking, fill = true,
        actions = {
            if (picking) SelectionActions(act, { pick(catalog.rows.orEmpty().map(Item::id).toSet()) }, movable)
            else {
                if (named) IconButton({ searching = true }) {
                    GlyphIcon(Glyph.Search, description = stringResource(R.string.search))
                }
                ListMenu(layout.shape, if (group.canWrite && !rows.isNullOrEmpty()) { { list.choosing = true } } else null,
                    query.archive?.let { archive -> { show(archive) } }, page?.actions.orEmpty())
            }
        },
        title = {
            if (picking) {
                ScreenTitle(pluralStringResource(R.plurals.selected_count, picked.size, picked.size))
                return@AppScreen
            }
            if (page != null && named) {
                page.title()
                return@AppScreen
            }
            val subject = subject(start, areas, places, types, lookups)
            val placeholder = if (subject != null) stringResource(R.string.search_in, subject) else catalog.total?.takeIf { it > 0 && query == CatalogQuery(sort = query.sort) }
                ?.let { pluralStringResource(R.plurals.search_item_count, it, it) } ?: stringResource(R.string.search)
            SearchPill(query.search, { change(query.copy(search = it)) }, placeholder, gap = 0.dp, ready = searching) {
                if (query.search.isEmpty() && scanLabel != null) IconButton(onClick = scanLabel) {
                    GlyphIcon(Glyph.Scan, description = stringResource(R.string.scan_label))
                }
                AccountButton()
            }
        },
        fab = {
            // A new item is in use, so it has no place in the archive.
            if (group.canWrite && !picking && !start.archived) Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                SmallFloatingActionButton(onClick = add, containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                    contentColor = MaterialTheme.colorScheme.onSurface) {
                    GlyphIcon(Glyph.Add, description = stringResource(R.string.add_item))
                }
                val label = stringResource(R.string.scan_item)
                ExtendedFloatingActionButton(onClick = scanItem, expanded = atTop, text = { Text(label) },
                    icon = { GlyphIcon(Glyph.Camera, description = label) })
            }
        },
        // The chosen filters say what the list shows, so they stay in sight. Without them the row scrolls away with the list.
        below = {
            if (!picking) page?.tabs?.invoke()
            if (narrowed && !picking) Box(Modifier.padding(bottom = 4.dp)) { filterRow(16.dp) }
        },
    ) { padding ->
        val edge = padding.calculateStartPadding(LocalLayoutDirection.current)
        val spacing = PaddingValues(start = edge, top = padding.calculateTopPadding(),
            bottom = padding.calculateBottomPadding() + if (group.canWrite) 144.dp else 16.dp)
        val filters: @Composable () -> Unit = {
            Column {
                if (!narrowed && (rows?.isEmpty() != true || catalog.loading)) filterRow(if (view == ItemsView.Rows) 16.dp else 0.dp)
                if (catalog.loading && !pulled && rows != null) LinearProgressIndicator(Modifier.fillMaxWidth().height(2.dp))
                FailureRow(catalog.failure, refresh)
                when {
                    rows == null && catalog.failure == null -> if (view == ItemsView.Rows) SkeletonRows() else SkeletonCards()
                    rows?.isEmpty() == true && !catalog.loading -> {
                        EmptyInventory(if (start.archived) Glyph.Archive else Glyph.Box, stringResource(when {
                            narrowed -> R.string.no_items
                            start.archived -> R.string.empty_archive
                            start != CatalogQuery() -> R.string.no_items_here
                            else -> R.string.empty_inventory
                        }), if (narrowed || !group.canWrite || start.archived) null else stringResource(R.string.empty_inventory_hint))
                    }
                }
            }
        }
        Refreshable(catalog.loading && pulled, { pulled = true; refresh() }, padding.calculateTopPadding()) {
            if (view != ItemsView.Rows) LazyVerticalGrid(
                if (view == ItemsView.Tiles) PhotoColumns else CardColumns, Modifier.fillMaxSize(), layout.grid(view), contentPadding = PaddingValues(
                    start = 16.dp + edge, end = 16.dp, top = spacing.calculateTopPadding(), bottom = spacing.calculateBottomPadding()),
                horizontalArrangement = Arrangement.spacedBy(CardGap), verticalArrangement = Arrangement.spacedBy(CardGap),
            ) {
                item(key = "filters", span = { GridItemSpan(maxLineSpan) }) { filters() }
                items(rows.orEmpty(), key = Item::id) { item ->
                    Box(Modifier.animateItem(fadeInSpec = null)) {
                        val photo = photos.rememberCover(item.cover, CoverSize.Tile)
                        val mark = if (picking) item.id in picked else null
                        val hold = if (group.canWrite) { { toggle(item.id) } } else null
                        if (view == ItemsView.Tiles) InventoryTile(item, photo, location(item), item.id == selected,
                            catalog.activity[item.id], mark, hold) { tap(item.id) }
                        else InventoryCard(item, photo, location(item), group.currency, catalog.activity[item.id], mark, hold) { tap(item.id) }
                    }
                }
                if (catalog.hasMore) item(key = "more", span = { GridItemSpan(maxLineSpan) }) { MoreItems(catalog, layout) }
                else if (archive != null) item(key = "archive", span = { GridItemSpan(maxLineSpan) }) { ArchiveRow(catalog.archived, 0.dp) { show(archive) } }
            } else LazyColumn(Modifier.fillMaxSize(), layout.list, contentPadding = spacing) {
                item(key = "filters") { filters() }
                items(rows.orEmpty(), key = Item::id) { item ->
                    Box(Modifier.animateItem(fadeInSpec = null)) {
                        InventoryRow(item, photos.rememberCover(item.cover, CoverSize.Row), location(item),
                            item.id == selected, catalog.activity[item.id], if (picking) item.id in picked else null,
                            if (group.canWrite) { { toggle(item.id) } } else null) { tap(item.id) }
                    }
                }
                if (catalog.hasMore) item(key = "more") { MoreItems(catalog, layout) }
                else if (archive != null) item(key = "archive") { ArchiveRow(catalog.archived, 16.dp) { show(archive) } }
            }
        }
        // The next page is requested before the end of the list comes into view.
        LaunchedEffect(catalog, view) {
            snapshotFlow {
                val count = catalog.rows?.size ?: 0
                Triple(count, catalog.hasMore && !catalog.loading, layout.last(view) >= count - 10)
            }.distinctUntilChanged().filter { (count, more, near) -> count > 0 && more && near }.collect { catalog.more() }
        }
    }
    if (filtering) CatalogFilters(query, start, catalog.total, types, areas, places, lookups, ::change) { filtering = false }
}

@Composable
private fun MoreItems(catalog: Catalog, layout: InventoryLayout) {
    var retry by remember { mutableIntStateOf(0) }
    LaunchedEffect(retry, layout) { if (retry > 0) catalog.more() }
    LoadMoreRow(catalog.nextFailure) { retry++ }
}

/** The way to the items that are no longer in use, at the end of the list that leaves them out. */
@Composable
private fun ArchiveRow(count: Int, margin: Dp, open: () -> Unit) = Surface(
    open, Modifier.fillMaxWidth().padding(horizontal = margin, vertical = 12.dp), shape = MaterialTheme.shapes.medium,
    color = MaterialTheme.colorScheme.surfaceContainer,
) {
    Row(Modifier.heightIn(min = 56.dp).padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        GlyphIcon(Glyph.Archive, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Column(Modifier.weight(1f)) {
            Text(stringResource(R.string.archive_count, count), style = MaterialTheme.typography.bodyLarge)
            Text(stringResource(R.string.archive_hint), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        GlyphIcon(Glyph.Chevron, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun FilterRow(
    query: CatalogQuery, start: CatalogQuery, change: (CatalogQuery) -> Unit, areas: List<Area>, types: List<ItemType>, lookups: ItemLookups, places: List<Place>,
    margin: Dp, along: LazyListState, openFilters: () -> Unit, saveView: () -> Unit, manageViews: () -> Unit,
) {
    var choosing by remember { mutableStateOf(false) }
    val filtered = query.narrows(start)
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        LazyRow(Modifier.weight(1f), along, contentPadding = PaddingValues(start = margin, end = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            item(key = "filters") {
                FilterChip(query.narrows(start) || query.sort.isNotEmpty(), openFilters,
                    label = { Text(stringResource(R.string.filters)) },
                    leadingIcon = { GlyphIcon(Glyph.Filter, Modifier.size(18.dp)) })
            }
            val current = lookups.views.firstOrNull { filtered && CatalogQuery.parse(it.text("query")) == query }
            val views: LazyListScope.() -> Unit = { if (start == CatalogQuery() && lookups.views.isNotEmpty() || filtered) item(key = "views") {
                Box {
                    FilterChip(current != null, { choosing = true }, label = { Text(current?.text("name") ?: stringResource(R.string.views)) },
                        leadingIcon = { GlyphIcon(Glyph.Bookmark, Modifier.size(18.dp)) },
                        trailingIcon = { GlyphIcon(Glyph.Down, Modifier.size(18.dp)) })
                    DropdownMenu(choosing, { choosing = false }) {
                        lookups.views.forEach { view ->
                            DropdownMenuItem({ Text(view.text("name")) }, enabled = view.values.isNull("query_error") && CatalogQuery.parse(view.text("query")).fits(start),
                                leadingIcon = { GlyphIcon(if (view.id == current?.id) Glyph.Check else Glyph.Bookmark) },
                                onClick = { choosing = false; change(CatalogQuery.parse(view.text("query"))) })
                        }
                        if (lookups.views.isNotEmpty()) HorizontalDivider()
                        if (filtered && current == null) DropdownMenuItem({ Text(stringResource(R.string.save_view)) },
                            leadingIcon = { GlyphIcon(Glyph.Add) }, onClick = { choosing = false; saveView() })
                        if (lookups.views.isNotEmpty()) DropdownMenuItem({ Text(stringResource(R.string.manage_views)) },
                            leadingIcon = { GlyphIcon(Glyph.Settings) }, onClick = { choosing = false; manageViews() })
                    }
                }
            } }
            val area = areas.firstOrNull { it.id == query.area && it.id != start.area }
            val place = places.firstOrNull { it.id == query.place && it.id != start.place }
            val type = types.firstOrNull { it.slug == query.type && it.slug != start.type }
            val seller = lookups.sellers.firstOrNull { it.id == query.seller && it.id != start.seller }
            if (area != null) item(key = "area") { ActiveFilter(area.name) { change(query.copy(area = "")) } }
            if (place != null) item(key = "place") { ActiveFilter(place.name) { change(query.copy(place = "")) } }
            if (type != null) item(key = "type") { ActiveFilter(itemTypeLabel(type)) { change(query.copy(type = "")) } }
            if (seller != null) item(key = "seller") { ActiveFilter(seller.text("name")) { change(query.copy(seller = "")) } }
            items(query.tags - start.tags, key = { "tag-$it" }) { tag -> ActiveFilter(lookups.tagLabel(tag)) { change(query.copy(tags = query.tags - tag)) } }
            items(query.missing.toList(), key = { it }) { gap ->
                ActiveFilter(stringResource(gapLabel(gap))) { change(query.copy(missing = query.missing - gap)) }
            }
            if (query.archived && !start.archived) item(key = "archived") { ActiveFilter(stringResource(R.string.archive)) { change(query.copy(archived = false)) } }
            if (!query.active) item(key = "all") { ActiveFilter(stringResource(R.string.with_archive)) { change(query.copy(active = true)) } }
            if (query.other.isNotEmpty()) item(key = "other") {
                ActiveFilter(stringResource(R.string.other_conditions, query.other.size)) { change(query.copy(other = emptyList())) }
            }
            ItemStatus.entries.firstOrNull { it.code == query.status }?.let { status ->
                item(key = "status") { ActiveFilter(stringResource(status.label)) { change(query.copy(status = "")) } }
            }
            WarrantyState.entries.firstOrNull { it.code == query.warranty && it != WarrantyState.Expiring }?.let { state ->
                item(key = "warranty") { ActiveFilter(stringResource(state.label)) { change(query.copy(warranty = "")) } }
            }
            // The quick filters that are on stand with the chosen ones, and the rest follow.
            val quick = buildList<Triple<Int, Boolean, CatalogQuery>> {
                val expiring = query.warranty == WarrantyState.Expiring.code
                add(Triple(R.string.lent_out, query.lent, query.copy(lent = !query.lent)))
                add(Triple(R.string.warranty_expiring, expiring, query.copy(warranty = if (expiring) "" else WarrantyState.Expiring.code)))
                if (start.area.isEmpty() && start.place.isEmpty())
                    add(Triple(R.string.unassigned, query.unassigned, query.copy(unassigned = !query.unassigned, area = "", place = "")))
            }
            items(quick.filter { it.second }, key = { it.first }) { (label, _, next) -> ActiveFilter(stringResource(label)) { change(next) } }
            views()
            items(quick.filterNot { it.second }, key = { it.first }) { (label, _, next) ->
                FilterChip(false, { change(next) }, label = { Text(stringResource(label)) })
            }
        }
        if (query.narrows(start)) TextButton({ change(query.withoutFilters(start)) }, Modifier.padding(end = 4.dp)) {
            Text(stringResource(R.string.reset_filters))
        }
    }
}

/** What the list was opened for, or null for the list of everything. */
@Composable
internal fun subject(start: CatalogQuery, areas: List<Area>, places: List<Place>, types: List<ItemType>, lookups: ItemLookups): String? {
    val name = named(start, areas, places, types, lookups)
    if (!start.archived) return name
    return if (name == null) stringResource(R.string.archive) else stringResource(R.string.archive_of, name)
}

@Composable
private fun named(start: CatalogQuery, areas: List<Area>, places: List<Place>, types: List<ItemType>, lookups: ItemLookups): String? =
    areas.firstOrNull { it.id == start.area }?.name ?: places.firstOrNull { it.id == start.place }?.name
        ?: types.firstOrNull { it.slug == start.type }?.let { itemTypeLabel(it) }
        ?: lookups.sellers.firstOrNull { it.id == start.seller }?.text("name") ?: start.tags.firstOrNull()?.let(lookups::tagLabel)

internal fun gapLabel(gap: String) = when (gap) {
    "no_photo" -> R.string.gap_photo
    "no_purchase_price" -> R.string.gap_price
    "no_purchase_date" -> R.string.gap_date
    else -> R.string.gap_tags
}

@Composable
private fun ActiveFilter(label: String, clear: () -> Unit) = InputChip(
    selected = true, onClick = clear, label = { Text(label) },
    trailingIcon = { GlyphIcon(Glyph.Close, Modifier.size(18.dp), stringResource(R.string.remove_filter)) },
)
