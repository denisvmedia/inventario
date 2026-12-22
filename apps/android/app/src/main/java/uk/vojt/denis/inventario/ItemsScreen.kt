package uk.vojt.denis.inventario

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filter

@Composable
internal fun ItemsScreen(
    modifier: Modifier, group: Group, catalog: Catalog, query: CatalogQuery, change: (CatalogQuery) -> Unit,
    areas: List<Area>, places: List<Place>, types: List<ItemType>, layout: InventoryLayout, photos: Photos,
    selected: String?, account: Account?, refresh: () -> Unit, open: (String) -> Unit, picked: Set<String>, pick: (Set<String>) -> Unit,
    act: (ItemTask) -> Unit, movable: Boolean, lookups: ItemLookups, saveView: () -> Unit, manageViews: () -> Unit,
    add: () -> Unit, scanItem: () -> Unit, scanLabel: () -> Unit, openSettings: (() -> Unit)?,
) {
    val picking = picked.isNotEmpty()
    fun toggle(id: String) = pick(if (id in picked) picked - id else picked + id)
    fun tap(id: String) = if (picking) toggle(id) else open(id)
    BackHandler(enabled = picking) { pick(emptySet()) }
    var filtering by rememberSaveable { mutableStateOf(false) }
    var pulled by remember { mutableStateOf(false) }
    val haptics = LocalHapticFeedback.current
    LaunchedEffect(catalog.loading) { if (!catalog.loading) pulled = false }
    BackHandler(enabled = !picking && (query.search.isNotEmpty() || query.filters > 0)) {
        change(if (query.search.isNotEmpty()) query.copy(search = "") else query.withoutFilters())
    }
    val rows = catalog.rows
    val noArea = stringResource(R.string.unassigned)
    fun location(item: Item): String? =
        areas.firstOrNull { it.id == item.areaId }?.let { areaName(it, places) } ?: if (item.areaId == null) noArea else null
    val atTop by remember {
        derivedStateOf { if (layout.showGrid) layout.grid.firstVisibleItemIndex == 0 else layout.list.firstVisibleItemIndex == 0 }
    }

    AppScreen(
        modifier = modifier, atTop = { atTop }, back = if (picking) { { pick(emptySet()) } } else null, close = picking, hidesOnScroll = !picking,
        actions = {
            if (picking) SelectionActions(act, { pick(catalog.rows.orEmpty().map(Item::id).toSet()) }, movable)
        },
        title = {
            if (picking) {
                ScreenTitle(pluralStringResource(R.plurals.selected_count, picked.size, picked.size))
                return@AppScreen
            }
            val placeholder = catalog.total?.takeIf { query == query.copy(search = "").withoutFilters() }
                ?.let { pluralStringResource(R.plurals.search_item_count, it, it) } ?: stringResource(R.string.search)
            SearchPill(query.search, { change(query.copy(search = it)) }, placeholder) {
                if (query.search.isEmpty()) IconButton(onClick = scanLabel) {
                    GlyphIcon(Glyph.Scan, description = stringResource(R.string.scan_label))
                }
                if (openSettings != null && account != null) AccountButton(account, openSettings)
            }
        },
        fab = {
            if (group.canWrite && !picking) Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                SmallFloatingActionButton(onClick = add, containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                    contentColor = MaterialTheme.colorScheme.onSurface) {
                    GlyphIcon(Glyph.Add, description = stringResource(R.string.add_item))
                }
                val label = stringResource(R.string.scan_item)
                ExtendedFloatingActionButton(onClick = scanItem, expanded = atTop, text = { Text(label) },
                    icon = { GlyphIcon(Glyph.Camera, description = label) })
            }
        },
    ) { padding ->
        val start = padding.calculateStartPadding(LocalLayoutDirection.current)
        val spacing = PaddingValues(start = start, top = padding.calculateTopPadding(),
            bottom = padding.calculateBottomPadding() + if (group.canWrite) 144.dp else 16.dp)
        val filters: @Composable () -> Unit = {
            Column {
                FilterRow(query, change, areas, types, lookups, places, layout.showGrid, openFilters = { filtering = true }, saveView, manageViews, toggle = {
                    haptics.performHapticFeedback(HapticFeedbackType.ContextClick)
                    layout.toggle()
                })
                if (catalog.loading && !pulled && rows != null) LinearProgressIndicator(Modifier.fillMaxWidth().height(2.dp))
                FailureRow(catalog.failure, refresh)
                when {
                    rows == null && catalog.failure == null -> SkeletonRows()
                    rows?.isEmpty() == true && !catalog.loading -> {
                        val narrowed = query.search.isNotEmpty() || query.filters > 0
                        EmptyInventory(Glyph.Box, stringResource(if (narrowed) R.string.no_items else R.string.empty_inventory),
                            if (narrowed || !group.canWrite) null else stringResource(R.string.empty_inventory_hint))
                    }
                }
            }
        }
        Refreshable(catalog.loading && pulled, { pulled = true; refresh() }, padding.calculateTopPadding()) {
            if (layout.showGrid) LazyVerticalGrid(
                GridCells.Adaptive(108.dp), Modifier.fillMaxSize(), layout.grid, contentPadding = PaddingValues(
                    start = 16.dp + start, end = 16.dp, top = spacing.calculateTopPadding(), bottom = spacing.calculateBottomPadding()),
                horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                item(key = "filters", span = { GridItemSpan(maxLineSpan) }) { filters() }
                items(rows.orEmpty(), key = Item::id) { item ->
                    Box(Modifier.animateItem()) {
                        InventoryTile(item, photos.rememberCover(item.cover, CoverSize.Tile), location(item),
                            item.id == selected, catalog.activity[item.id], if (picking) item.id in picked else null,
                            if (group.canWrite) { { toggle(item.id) } } else null) { tap(item.id) }
                    }
                }
                if (catalog.hasMore) item(key = "more", span = { GridItemSpan(maxLineSpan) }) {
                    MoreItems(catalog, layout)
                }
            } else LazyColumn(Modifier.fillMaxSize(), layout.list, contentPadding = spacing) {
                item(key = "filters") { filters() }
                items(rows.orEmpty(), key = Item::id) { item ->
                    Box(Modifier.animateItem()) {
                        InventoryRow(item, photos.rememberCover(item.cover, CoverSize.Row), location(item),
                            item.id == selected, catalog.activity[item.id], if (picking) item.id in picked else null,
                            if (group.canWrite) { { toggle(item.id) } } else null) { tap(item.id) }
                    }
                }
                if (catalog.hasMore) item(key = "more") { MoreItems(catalog, layout) }
            }
        }
        // The next page is requested before the end of the list comes into view.
        LaunchedEffect(catalog, layout.showGrid) {
            snapshotFlow {
                val count = catalog.rows?.size ?: 0
                val last = if (layout.showGrid) layout.grid.layoutInfo.visibleItemsInfo.lastOrNull()?.index
                else layout.list.layoutInfo.visibleItemsInfo.lastOrNull()?.index
                Triple(count, catalog.hasMore && !catalog.loading, (last ?: 0) >= count - 10)
            }.distinctUntilChanged().filter { (count, more, near) -> count > 0 && more && near }.collect { catalog.more() }
        }
    }
    if (filtering) CatalogFilters(query, catalog.total, types, areas, places, lookups, change) { filtering = false }
}

@Composable
private fun MoreItems(catalog: Catalog, layout: InventoryLayout) {
    var retry by remember { mutableIntStateOf(0) }
    LaunchedEffect(retry, layout) { if (retry > 0) catalog.more() }
    LoadMoreRow(catalog.nextFailure) { retry++ }
}

@Composable
internal fun AccountButton(account: Account, open: () -> Unit) {
    val label = stringResource(R.string.settings)
    val initials = account.name.ifBlank { account.email }.split(' ', '.', '@').filter(String::isNotBlank)
        .take(2).joinToString("") { it.take(1).uppercase() }
    Box(Modifier.size(48.dp).clip(CircleShape).clickable(onClick = open), contentAlignment = Alignment.Center) {
        Surface(Modifier.size(36.dp), shape = CircleShape, color = MaterialTheme.colorScheme.primary) {
            Box(contentAlignment = Alignment.Center) {
                Text(initials, Modifier.clearAndSetSemantics { contentDescription = label },
                    style = MaterialTheme.typography.labelLarge)
            }
        }
    }
}

@Composable
private fun FilterRow(
    query: CatalogQuery, change: (CatalogQuery) -> Unit, areas: List<Area>, types: List<ItemType>, lookups: ItemLookups, places: List<Place>,
    grid: Boolean, openFilters: () -> Unit, saveView: () -> Unit, manageViews: () -> Unit, toggle: () -> Unit,
) {
    var views by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        LazyRow(Modifier.weight(1f), contentPadding = PaddingValues(start = if (grid) 0.dp else 16.dp, end = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            item(key = "filters") {
                FilterChip(query.filters > 0 || query.sort.isNotEmpty(), openFilters,
                    label = { Text(stringResource(R.string.filters)) },
                    leadingIcon = { GlyphIcon(Glyph.Filter, Modifier.size(18.dp)) })
            }
            val current = lookups.views.firstOrNull { query.filters > 0 && CatalogQuery.parse(it.text("query")) == query }
            if (lookups.views.isNotEmpty() || query.filters > 0) item(key = "views") {
                Box {
                    FilterChip(current != null, { views = true }, label = { Text(current?.text("name") ?: stringResource(R.string.views)) },
                        leadingIcon = { GlyphIcon(Glyph.Bookmark, Modifier.size(18.dp)) },
                        trailingIcon = { GlyphIcon(Glyph.Down, Modifier.size(18.dp)) })
                    DropdownMenu(views, { views = false }) {
                        lookups.views.forEach { view ->
                            DropdownMenuItem({ Text(view.text("name")) }, enabled = view.values.isNull("query_error"),
                                leadingIcon = { GlyphIcon(if (view.id == current?.id) Glyph.Check else Glyph.Bookmark) },
                                onClick = { views = false; change(CatalogQuery.parse(view.text("query"))) })
                        }
                        if (lookups.views.isNotEmpty()) HorizontalDivider()
                        if (query.filters > 0 && current == null) DropdownMenuItem({ Text(stringResource(R.string.save_view)) },
                            leadingIcon = { GlyphIcon(Glyph.Add) }, onClick = { views = false; saveView() })
                        if (lookups.views.isNotEmpty()) DropdownMenuItem({ Text(stringResource(R.string.manage_views)) },
                            leadingIcon = { GlyphIcon(Glyph.Settings) }, onClick = { views = false; manageViews() })
                    }
                }
            }
            val area = areas.firstOrNull { it.id == query.area }
            val place = places.firstOrNull { it.id == query.place }
            val type = types.firstOrNull { it.slug == query.type }
            val seller = lookups.sellers.firstOrNull { it.id == query.seller }
            if (area != null) item(key = "area") { ActiveFilter(area.name) { change(query.copy(area = "")) } }
            if (place != null) item(key = "place") { ActiveFilter(place.name) { change(query.copy(place = "")) } }
            if (type != null) item(key = "type") { ActiveFilter(itemTypeLabel(type)) { change(query.copy(type = "")) } }
            if (seller != null) item(key = "seller") { ActiveFilter(seller.text("name")) { change(query.copy(seller = "")) } }
            items(query.tags, key = { "tag-$it" }) { tag -> ActiveFilter(lookups.tagLabel(tag)) { change(query.copy(tags = query.tags - tag)) } }
            items(query.missing.toList(), key = { it }) { gap ->
                ActiveFilter(stringResource(gapLabel(gap))) { change(query.copy(missing = query.missing - gap)) }
            }
            if (query.other.isNotEmpty()) item(key = "other") {
                ActiveFilter(stringResource(R.string.other_conditions, query.other.size)) { change(query.copy(other = emptyList())) }
            }
            ItemStatus.entries.firstOrNull { it.code == query.status }?.let { status ->
                item(key = "status") { ActiveFilter(stringResource(status.label)) { change(query.copy(status = "")) } }
            }
            WarrantyState.entries.firstOrNull { it.code == query.warranty && it != WarrantyState.Expiring }?.let { state ->
                item(key = "warranty") { ActiveFilter(stringResource(state.label)) { change(query.copy(warranty = "")) } }
            }
            item(key = "lent") {
                FilterChip(query.lent, { change(query.copy(lent = !query.lent)) },
                    label = { Text(stringResource(R.string.lent_out)) })
            }
            item(key = "expiring") {
                val on = query.warranty == WarrantyState.Expiring.code
                FilterChip(on, { change(query.copy(warranty = if (on) "" else WarrantyState.Expiring.code)) },
                    label = { Text(stringResource(R.string.warranty_expiring)) })
            }
            item(key = "unassigned") {
                FilterChip(query.unassigned, { change(query.copy(unassigned = !query.unassigned, area = "", place = "")) },
                    label = { Text(stringResource(R.string.unassigned)) })
            }
        }
        IconButton(onClick = toggle, modifier = Modifier.padding(end = if (grid) 0.dp else 8.dp)) {
            GlyphIcon(if (grid) Glyph.List else Glyph.Grid,
                description = stringResource(if (grid) R.string.show_list else R.string.show_grid))
        }
    }
}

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
